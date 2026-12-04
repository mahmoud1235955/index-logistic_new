import { Body, Controller, Get, Headers, Param, Post } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { fail, parse, uuid } from '../identity/security';
import { commercialRole } from './commercial-chat';

const field = z.enum(['companyName', 'contactEmail', 'contactPhone', 'website']);
const requestInput = z.strictObject({ companyId: uuid, fields: z.array(field).min(1).max(4),
  expiresAt: z.iso.datetime({ offset: true }).transform(value => new Date(value)), consent: z.literal(true) });
const decision = z.discriminatedUnion('approve', [z.strictObject({ approve: z.literal(true),
  reference: z.string().trim().regex(/^[A-Za-z0-9][A-Za-z0-9 ._:/-]{3,159}$/) }), z.strictObject({ approve: z.literal(false) })]);

@Controller('community/disclosures')
export class DisclosureController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  private async user(header: string | undefined) {
    if (process.env.NODE_ENV === 'production') fail(503, 'COMMUNITY_LOCAL_ONLY');
    return this.auth.identify(header);
  }

  private async reviewer(header: string | undefined) {
    if (process.env.NODE_ENV === 'production') fail(503, 'COMMUNITY_LOCAL_ONLY');
    const { userId } = await this.auth.identifyStaff(header, true);
    const user = await this.db.user.findUnique({ where: { id: userId }, select: { directoryReviewer: true } });
    if (!user?.directoryReviewer) fail(403, 'DISCLOSURE_REVIEW_REQUIRED');
    return userId;
  }

  private async member(tx: Prisma.TransactionClient, organizationId: string, userId: string) {
    return tx.membership.findFirst({ where: { organizationId, userId, role: { in: ['owner', 'admin'] } }, select: { userId: true } });
  }

  private lock(tx: Prisma.TransactionClient, id: string) {
    return tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${id}::uuid FOR NO KEY UPDATE`;
  }

  @Get('review')
  async queue(@Headers('authorization') header: string | undefined) {
    const reviewer = await this.reviewer(header);
    const memberships = await this.db.membership.findMany({ where: { userId: reviewer }, select: { organizationId: true } });
    return { data: await this.db.disclosureRequest.findMany({ where: { state: 'pending', expiresAt: { gt: new Date() },
      authorizedBy: { not: reviewer }, organizationId: { notIn: memberships.map(row => row.organizationId) } },
    orderBy: { authorizedAt: 'asc' }, take: 50 }) };
  }

  @Get('organizations/:id')
  async history(@Headers('authorization') header: string | undefined, @Param('id') id: string) {
    const actorId = await this.user(header);
    const organizationId = parse(uuid, id);
    if (!await this.member(this.db, organizationId, actorId)) fail(404, 'DISCLOSURE_UNAVAILABLE');
    const [requests, audit, grant] = await Promise.all([
      this.db.disclosureRequest.findMany({ where: { organizationId }, orderBy: { authorizedAt: 'desc' }, take: 50 }),
      this.db.disclosureAudit.findMany({ where: { organizationId }, orderBy: { createdAt: 'desc' }, take: 100 }),
      this.db.importerDisclosure.findUnique({ where: { organizationId }, select: { fields: true, expiresAt: true, revokedAt: true } }),
    ]);
    return { requests, audit, grant };
  }

  @Post('organizations/:id')
  async submit(@Headers('authorization') header: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const actorId = await this.user(header);
    const organizationId = parse(uuid, id);
    const input = parse(requestInput, body);
    if (input.expiresAt <= new Date() || input.expiresAt.getTime() > Date.now() + 366 * 86400_000) fail(400, 'INVALID_DISCLOSURE_EXPIRY');
    return this.db.$transaction(async tx => {
      await this.lock(tx, organizationId);
      if (!await this.member(tx, organizationId, actorId)) fail(404, 'DISCLOSURE_UNAVAILABLE');
      const company = await tx.company.findFirst({ where: { id: input.companyId, organizationId, published: true, suspendedAt: null,
        organization: { commercialProfile: commercialRole('importer', true) } }, select: { id: true, revision: true } });
      if (!company) fail(404, 'DISCLOSURE_UNAVAILABLE');
      if (await tx.disclosureRequest.count({ where: { organizationId, authorizedAt: { gt: new Date(Date.now() - 86400_000) } } }) >= 5) {
        fail(429, 'DISCLOSURE_RATE_LIMITED');
      }
      const request = await tx.disclosureRequest.create({ data: { organizationId, companyId: company.id, companyRevision: company.revision,
        authorizedBy: actorId, fields: [...new Set(input.fields)], expiresAt: input.expiresAt } });
      await tx.disclosureAudit.create({ data: { organizationId, actorId, requestId: request.id, action: 'consentRecorded' } });
      return { id: request.id, state: request.state };
    });
  }

  @Post('review/:id')
  async decide(@Headers('authorization') header: string | undefined, @Param('id') raw: string, @Body() body: unknown) {
    const actorId = await this.reviewer(header);
    const id = parse(uuid, raw);
    const input = parse(decision, body);
    return this.db.$transaction(async tx => {
      const initial = await tx.disclosureRequest.findUnique({ where: { id }, select: { organizationId: true } });
      if (!initial) fail(404, 'DISCLOSURE_UNAVAILABLE');
      const { organizationId } = initial;
      await this.lock(tx, organizationId);
      const row = await tx.disclosureRequest.findUniqueOrThrow({ where: { id } });
      if (row.authorizedBy === actorId || await tx.membership.findFirst({ where: { organizationId, userId: actorId }, select: { userId: true } })) {
        fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      }
      if (row.state !== 'pending' || row.expiresAt <= new Date()) fail(409, 'DISCLOSURE_STALE');
      if (input.approve) {
        const company = await tx.company.findFirst({ where: { id: row.companyId, organizationId, revision: row.companyRevision,
          published: true, suspendedAt: null, organization: { commercialProfile: commercialRole('importer', true) } }, select: { id: true } });
        if (!company || !await this.member(tx, organizationId, row.authorizedBy)) fail(409, 'DISCLOSURE_STALE');
        const grant = { companyId: row.companyId, companyRevision: row.companyRevision, fields: row.fields, authorizedBy: row.authorizedBy,
          authorizedAt: row.authorizedAt, approvedBy: actorId, approvedAt: new Date(), expiresAt: row.expiresAt,
          approvalReference: input.reference, revokedAt: null };
        await tx.importerDisclosure.upsert({ where: { organizationId }, create: { organizationId, ...grant }, update: grant });
        await tx.disclosureRequest.updateMany({ where: { organizationId, state: 'pending', id: { not: id } }, data: { state: 'revoked' } });
      }
      const state = input.approve ? 'approved' : 'rejected';
      await tx.disclosureRequest.update({ where: { id }, data: { state } });
      await tx.disclosureAudit.create({ data: { organizationId, actorId, requestId: id, action: state,
        reference: input.approve ? input.reference : undefined } });
      return { state };
    });
  }

  @Post('organizations/:id/revoke')
  async revoke(@Headers('authorization') header: string | undefined, @Param('id') id: string) {
    const actorId = await this.user(header);
    const organizationId = parse(uuid, id);
    return this.db.$transaction(async tx => {
      await this.lock(tx, organizationId);
      if (!await this.member(tx, organizationId, actorId)) fail(404, 'DISCLOSURE_UNAVAILABLE');
      await tx.importerDisclosure.updateMany({ where: { organizationId, revokedAt: null }, data: { revokedAt: new Date() } });
      await tx.disclosureRequest.updateMany({ where: { organizationId, state: { in: ['pending', 'approved'] } }, data: { state: 'revoked' } });
      await tx.disclosureAudit.create({ data: { organizationId, actorId, action: 'revoked' } });
      return { revoked: true };
    });
  }
}
