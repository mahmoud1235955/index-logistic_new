import { privateReviewEnabled } from '../config';
import { Body, Controller, Get, Headers, Param, Post, Put } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import { functionalTesting } from '../config';
import { AuthService } from '../identity/auth.service';
import { fail, parse, uuid } from '../identity/security';
import { BillingService, sandboxProvider } from './billing.service';
import { commercialRole } from '../community/commercial-chat';

@Controller('billing/admin')
export class BillingAdminController {
  constructor(private readonly db: Database, private readonly auth: AuthService, private readonly billing: BillingService) {}

  private async actor(header: string | undefined) {
    const session = await this.auth.identifyStaff(header, true);
    const user = await this.db.user.findUnique({ where: { id: session.userId }, select: { billingAdministrator: true } });
    if (!user?.billingAdministrator) fail(403, 'BILLING_ADMIN_REQUIRED');
    return session.userId;
  }

  @Get()
  async overview(@Headers('authorization') header: string | undefined) {
    await this.actor(header);
    const now = new Date();
    const [plans, orders, active, expired, revenue, deliveries] = await Promise.all([
      this.db.subscriptionPlan.findMany({ orderBy: { id: 'asc' } }),
      this.db.billingOrder.findMany({ orderBy: { createdAt: 'desc' }, take: 50, select: { id: true, organizationId: true, state: true,
        entitlement: { select: { id: true, state: true, currency: true, monthlyMinor: true, startsAt: true, expiresAt: true, revokedAt: true } } } }),
      this.db.subscriptionEntitlement.count({ where: { state: 'active', startsAt: { lte: now }, expiresAt: { gt: now }, revokedAt: null } }),
      this.db.subscriptionEntitlement.count({ where: { OR: [{ state: 'expired' }, { state: 'active', expiresAt: { lte: now } }] } }),
      this.db.subscriptionEntitlement.groupBy({ by: ['currency'], where: { billingOrder: { state: 'paid' } }, _sum: { monthlyMinor: true } }),
      this.db.notificationDelivery.groupBy({ by: ['channel', 'state'], _count: { _all: true } }),
    ]);
    return { plans, orders, active, expired, revenue, deliveries };
  }

  @Put('plan')
  async updatePlan(@Headers('authorization') header: string | undefined, @Body() body: unknown) {
    const actorId = await this.actor(header);
    const terms = parse(z.strictObject({ currency: z.string().regex(/^[A-Z]{3}$/), monthlyMinor: z.number().int().min(1).max(1_000_000),
      enabled: z.boolean() }), body);
    const id = 'supplier-monthly';
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "SubscriptionPlan" WHERE id = ${id} FOR NO KEY UPDATE`;
      const previous = await tx.subscriptionPlan.findUniqueOrThrow({ where: { id } });
      const plan = await tx.subscriptionPlan.update({ where: { id }, data: terms });
      await tx.billingAuditEvent.create({ data: { actorId, action: 'planUpdated', subject: id, details: { previous, plan } } });
      return plan;
    });
  }

  @Put('organizations/:id/roles')
  async mapRoles(@Headers('authorization') header: string | undefined, @Param('id') raw: string, @Body() body: unknown) {
    if (process.env.NODE_ENV === 'production' && !privateReviewEnabled()) fail(503, 'COMMERCIAL_ROLE_EDIT_DISABLED');
    const actorId = await this.actor(header);
    const organizationId = parse(uuid, raw);
    const role = z.enum(['supplier', 'importer']);
    const input = parse(z.strictObject({ roles: z.array(role).min(1).max(2), enabled: z.boolean(),
      reference: z.string().trim().regex(/^[A-Za-z0-9][A-Za-z0-9 ._:/-]{3,159}$/) }), body);
    const roles = [...new Set(input.roles)];
    return this.db.$transaction(async tx => {
      const rows = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR NO KEY UPDATE`;
      if (!rows.length) fail(404, 'ORGANIZATION_NOT_FOUND');
      if (await tx.membership.findFirst({ where: { organizationId, userId: actorId }, select: { userId: true } })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      if (!roles.includes('importer') && await tx.commercialProfile.findFirst({ where: { organizationId,
        ...commercialRole('importer') }, select: { organizationId: true } })) fail(409, 'IMPORTER_PRIVACY_CLASSIFICATION_REQUIRED');
      const data = { role: roles[0], secondaryRole: roles[1] ?? null, approvedAt: new Date(), revokedAt: input.enabled ? null : new Date() };
      const record = await tx.commercialProfile.upsert({ where: { organizationId }, create: { organizationId, ...data }, update: data });
      await tx.billingAuditEvent.create({ data: { actorId, action: 'commercialRolesReviewed', subject: organizationId,
        details: { roles, enabled: input.enabled, reference: input.reference } } });
      return record;
    });
  }

  @Post('entitlements/:id/revoke')
  async revoke(@Headers('authorization') header: string | undefined, @Param('id') raw: string, @Body() body: unknown) {
    const actorId = await this.actor(header);
    const id = parse(uuid, raw);
    const { reason } = parse(z.strictObject({ reason: z.enum(['privacy', 'policy', 'paymentDispute', 'correction']) }), body);
    return this.db.$transaction(async tx => {
      const entitlement = await tx.subscriptionEntitlement.findUnique({ where: { id }, select: { organizationId: true } });
      if (!entitlement) fail(404, 'ENTITLEMENT_NOT_FOUND');
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${entitlement.organizationId}::uuid FOR NO KEY UPDATE`;
      const result = await tx.subscriptionEntitlement.updateMany({ where: { id, revokedAt: null }, data: { revokedAt: new Date() } });
      if (result.count) {
        if (reason === 'paymentDispute') {
          const disputed = await tx.billingOrder.updateMany({ where: { entitlementId: id, state: 'paid' }, data: { state: 'disputed' } });
          if (disputed.count) await tx.subscriptionEntitlement.update({ where: { id }, data: { state: 'disputed' } });
        }
        await tx.billingAuditEvent.create({ data: { actorId, action: 'entitlementRevoked', subject: id, details: { reason } } });
      }
      return { revoked: true };
    });
  }

  @Post('orders/:id/reconcile')
  async reconcile(@Headers('authorization') header: string | undefined, @Param('id') raw: string) {
    if (functionalTesting()) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    const actorId = await this.actor(header);
    const provider = sandboxProvider(process.env);
    if (!provider) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    const id = parse(uuid, raw);
    await this.billing.reconcile(provider, id);
    await this.db.billingAuditEvent.create({ data: { actorId, action: 'providerReconciled', subject: id, details: {} } });
    return { reconciled: true };
  }
}
