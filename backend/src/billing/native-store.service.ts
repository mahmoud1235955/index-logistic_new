import { Injectable } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { commercialRole } from '../community/commercial-chat';
import { fail, parse, uuid } from '../identity/security';
import { nativeSandbox, type StoreName, type StoreVerifier } from './native-store-providers';

const input = z.strictObject({ organizationId: uuid, productId: z.string().max(150), evidence: z.string().min(10).max(24_000) });

@Injectable()
export class NativeStoreBillingService {
  constructor(private readonly db: Database) {}

  private async owner(tx: Prisma.TransactionClient, userId: string, organizationId: string) {
    if (!await tx.membership.findFirst({ where: { organizationId, userId, role: { in: ['owner', 'admin'] },
      organization: { commercialProfile: commercialRole('supplier', true), companies: { none: { suspendedAt: { not: null } } } } },
    select: { userId: true } })) fail(404, 'BILLING_ORGANIZATION_UNAVAILABLE');
  }

  async offer(userId: string, store: StoreName, organization: unknown) {
    const provider = await nativeSandbox(store, process.env);
    if (!provider) return { enabled: false };
    const organizationId = parse(uuid, organization);
    await this.owner(this.db, userId, organizationId);
    return { enabled: true, productId: provider.productId, accountToken: provider.account(organizationId) };
  }

  async verify(userId: string, store: StoreName, body: unknown) {
    const provider = await nativeSandbox(store, process.env);
    if (!provider) fail(503, 'STORE_VERIFICATION_DISABLED');
    return this.verifyWith(userId, store, body, provider);
  }

  async verifyWith(userId: string, store: StoreName, body: unknown, provider: StoreVerifier) {
    const { organizationId, productId, evidence } = parse(input, body);
    if (productId !== provider.productId) fail(422, 'STORE_PURCHASE_MISMATCH');
    await this.owner(this.db, userId, organizationId);
    const verifiedAt = new Date();
    const purchase = await provider.verify(evidence, provider.account(organizationId));
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR NO KEY UPDATE`;
      await this.owner(tx, userId, organizationId);
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${store + ':' + purchase.subscriptionHash}, 0))`;
      const key = { provider: store, subscriptionHash: purchase.subscriptionHash };
      const current = await tx.storePurchase.findUnique({ where: { provider_subscriptionHash: key }, include: { entitlement: true } });
      if (current && current.entitlement.organizationId !== organizationId) fail(422, 'STORE_PURCHASE_MISMATCH');
      if (current && (current.verifiedAt > verifiedAt || (current.entitlement.startsAt && current.entitlement.startsAt > purchase.startsAt))) {
        return { verified: true };
      }
      const plan = await tx.subscriptionPlan.findUniqueOrThrow({ where: { id: 'supplier-monthly' }, select: { id: true, currency: true, monthlyMinor: true } });
      const status = { startsAt: purchase.startsAt, expiresAt: purchase.expiresAt,
        state: purchase.active && purchase.expiresAt > new Date() ? 'active' as const : 'expired' as const };
      if (current) {
        await tx.subscriptionEntitlement.update({ where: { id: current.entitlementId }, data: status });
        await tx.storePurchase.update({ where: { provider_subscriptionHash: key }, data: { verifiedAt } });
      } else {
        await tx.storePurchase.create({ data: { ...key, verifiedAt, entitlement: { create: { organizationId,
          planId: plan.id, currency: plan.currency, monthlyMinor: plan.monthlyMinor, ...status } } } });
      }
      return { verified: true };
    });
  }
}
