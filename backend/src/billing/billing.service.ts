import { Injectable } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import { commercialRole } from '../community/commercial-chat';
import type { Prisma } from '../generated/prisma/client';
import { fail, parse, uuid } from '../identity/security';
import { notify } from '../notifications/notification-events';
import type { CheckoutOrder, PaymentProvider, VerifiedPayment } from './payment-provider';
import { PaymobSandbox, type PaymobSandboxConfig } from './paymob-sandbox';

const short = z.string().trim().min(1).max(100).refine(value => !/\p{Cc}/u.test(value));
const checkoutInput = z.strictObject({ id: uuid, billing: z.strictObject({
  firstName: short, lastName: short, phone: z.string().regex(/^\+[1-9]\d{6,14}$/), street: short,
  building: short, apartment: short, floor: short, city: short, state: short, country: z.string().regex(/^[A-Z]{2}$/),
}) });
const planId = 'supplier-monthly';

function nextMonth(start: Date) {
  const next = new Date(start);
  next.setUTCDate(1);
  next.setUTCMonth(next.getUTCMonth() + 1);
  const last = new Date(next);
  last.setUTCMonth(last.getUTCMonth() + 1);
  last.setUTCDate(0);
  next.setUTCDate(Math.min(start.getUTCDate(), last.getUTCDate()));
  return next;
}

export function sandboxProvider(env: NodeJS.ProcessEnv): PaymentProvider | undefined {
  if (env.NODE_ENV === 'production' || env.M7_PAYMOB_SANDBOX !== '1') return undefined;
  const config = z.object({ region: z.enum(['egypt', 'oman', 'saudi', 'uae']), secretKey: z.string(), publicKey: z.string(),
    hmacSecret: z.string(), ownerId: z.coerce.number().int().positive(), notificationUrl: z.url(), returnUrl: z.url(),
    integrations: z.record(z.string().regex(/^[A-Z]{3}$/), z.number().int().positive().safe()),
  }).parse({ region: env.M7_PAYMOB_REGION, secretKey: env.M7_PAYMOB_SECRET_KEY, publicKey: env.M7_PAYMOB_PUBLIC_KEY,
    hmacSecret: env.M7_PAYMOB_HMAC_SECRET, ownerId: env.M7_PAYMOB_OWNER_ID,
    notificationUrl: env.M7_PAYMOB_NOTIFICATION_URL, returnUrl: env.M7_PAYMOB_RETURN_URL,
    integrations: JSON.parse(env.M7_PAYMOB_TEST_INTEGRATIONS ?? '{}'),
  });
  const urls = { notificationUrl: new URL(config.notificationUrl), returnUrl: new URL(config.returnUrl) };
  return new PaymobSandbox({ ...config, ...urls, apiKey: env.M7_PAYMOB_API_KEY } satisfies PaymobSandboxConfig);
}

@Injectable()
export class BillingService {
  constructor(private readonly db: Database) {}

  async plans(userId: string) {
    const plan = await this.db.subscriptionPlan.findFirst({ where: { id: planId, enabled: true },
      select: { currency: true, monthlyMinor: true } });
    const memberships = await this.db.membership.findMany({ where: { userId, role: { in: ['owner', 'admin'] },
      organization: { commercialProfile: commercialRole('supplier', true) } },
    select: { organization: { select: { id: true, name: true } } }, orderBy: { organizationId: 'asc' }, take: 50 });
    return { plan, organizations: memberships.map(row => row.organization),
      sandboxCheckout: process.env.NODE_ENV !== 'production' && process.env.M7_PAYMOB_SANDBOX === '1' };
  }

  private async requireOwner(tx: Prisma.TransactionClient, organizationId: string, userId: string) {
    if (!await tx.membership.findFirst({ where: { organizationId, userId, role: { in: ['owner', 'admin'] },
      organization: { commercialProfile: commercialRole('supplier', true) } }, select: { userId: true } })) {
      fail(404, 'BILLING_ORGANIZATION_UNAVAILABLE');
    }
  }

  async history(userId: string, organizationId: string) {
    await this.requireOwner(this.db, organizationId, userId);
    return { data: await this.db.billingOrder.findMany({ where: { organizationId }, orderBy: { createdAt: 'desc' }, take: 50,
      select: { id: true, state: true, createdAt: true, paidTransactionId: true, entitlement: { select: { currency: true, monthlyMinor: true,
        state: true, startsAt: true, expiresAt: true, revokedAt: true } } } }).then(orders => orders.map(({ paidTransactionId, ...order }) =>
          ({ ...order, receiptAvailable: !!paidTransactionId }))) };
  }

  async receipt(userId: string, organizationId: string, orderId: string) {
    const order = await this.db.billingOrder.findFirst({ where: { id: orderId, organizationId, paidTransactionId: { not: null },
      entitlement: { organizationId, organization: { memberships: { some: { userId, role: { in: ['owner', 'admin'] } } } } } },
    select: { id: true, provider: true, state: true, paidTransactionId: true,
      events: { where: { state: 'paid' }, select: { providerTransactionId: true, receivedAt: true } },
      entitlement: { select: { currency: true, monthlyMinor: true, startsAt: true, expiresAt: true, revokedAt: true } } } });
    const paid = order?.events.find(event => event.providerTransactionId === order.paidTransactionId);
    if (!order || !paid) fail(404, 'RECEIPT_UNAVAILABLE');
    const { entitlement } = order;
    const rows = [['record', 'Index Logistics sandbox payment record (not a tax invoice)'], ['order', order.id],
      ['provider', order.provider], ['transaction', order.paidTransactionId], ['payment_status', order.state],
      ['currency', entitlement.currency], ['original_amount_minor', entitlement.monthlyMinor], ['verified_at_utc', paid.receivedAt.toISOString()],
      ['access_starts_at_utc', entitlement.startsAt?.toISOString()], ['access_ends_at_utc', entitlement.expiresAt?.toISOString()],
      ['access_revoked_at_utc', entitlement.revokedAt?.toISOString()]];
    return Buffer.from(rows.map(row => row.map(value => {
      const cell = String(value ?? '');
      return '"' + (/^[=+\-@\t\r]/.test(cell) ? "'" : '') + cell.replaceAll('"', '""') + '"';
    }).join(',')).join('\r\n') + '\r\n');
  }

  async checkout(userId: string, organizationId: string, body: unknown, provider: PaymentProvider) {
    const input = parse(checkoutInput, body);
    const request = await this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR NO KEY UPDATE`;
      await this.requireOwner(tx, organizationId, userId);
      if (await tx.billingOrder.findFirst({ where: { OR: [{ id: input.id }, { organizationId, state: 'pending',
        createdAt: { gt: new Date(Date.now() - 30 * 60_000) } }] }, select: { id: true } })) fail(409, 'CHECKOUT_ALREADY_REQUESTED');
      const plan = await tx.subscriptionPlan.findFirst({ where: { id: planId, enabled: true } });
      if (!plan) fail(503, 'SUBSCRIPTION_PLAN_UNAVAILABLE');
      const user = await tx.user.findUniqueOrThrow({ where: { id: userId }, select: { email: true } });
      await tx.billingOrder.create({ data: { id: input.id, organizationId, requestedBy: userId, provider: provider.name,
        entitlement: { create: { organizationId, planId: plan.id, currency: plan.currency, monthlyMinor: plan.monthlyMinor } } } });
      return { id: input.id, currency: plan.currency, amountMinor: plan.monthlyMinor,
        billing: { ...input.billing, email: user.email } } satisfies CheckoutOrder;
    });
    const checkout = await provider.createCheckout(request);
    await this.db.billingOrder.update({ where: { id: request.id }, data: { providerOrderId: checkout.providerOrderId } });
    return { id: request.id, checkoutUrl: checkout.checkoutUrl.href };
  }

  async processed(provider: PaymentProvider, body: unknown, signature: unknown) {
    await this.applyPayment(provider.name, provider.verifyNotification(body, signature));
  }

  async reconcile(provider: PaymentProvider, orderId: string) {
    if (!provider.inquire) fail(503, 'PAYMENT_RECONCILIATION_DISABLED');
    const order = await this.db.billingOrder.findFirst({ where: { id: orderId, provider: provider.name }, select: { providerOrderId: true } });
    if (!order?.providerOrderId) fail(404, 'PAYMENT_ORDER_UNAVAILABLE');
    await this.applyPayment(provider.name, await provider.inquire(order.providerOrderId));
  }

  private async applyPayment(provider: string, event: VerifiedPayment) {
    return this.db.$transaction(async tx => {
      const initial = await tx.billingOrder.findUnique({ where: { provider_providerOrderId: {
        provider, providerOrderId: event.providerOrderId,
      } }, select: { id: true, organizationId: true } });
      if (!initial) fail(404, 'PAYMENT_ORDER_UNAVAILABLE');
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${initial.organizationId}::uuid FOR NO KEY UPDATE`;
      const order = await tx.billingOrder.findUniqueOrThrow({ where: { id: initial.id }, include: { entitlement: true } });
      if (order.entitlement.organizationId !== order.organizationId || order.entitlement.monthlyMinor !== event.amountMinor ||
        order.entitlement.currency !== event.currency) fail(422, 'PAYMENT_TERMS_MISMATCH');
      const observed = await tx.billingEvent.createMany({ data: { orderId: order.id, providerTransactionId: event.transactionId,
        state: event.state }, skipDuplicates: true });
      if (!observed.count || ['cancelled', 'refunded', 'disputed'].includes(order.state)) return;
      if (order.paidTransactionId && order.paidTransactionId !== event.transactionId) return;
      if (event.state === 'paid' && order.state !== 'paid') {
        if (order.entitlement.revokedAt) return;
        const now = new Date();
        const latest = await tx.subscriptionEntitlement.findFirst({ where: { organizationId: order.organizationId,
          state: 'active', revokedAt: null, expiresAt: { gt: now } }, orderBy: { expiresAt: 'desc' }, select: { expiresAt: true } });
        const startsAt = latest?.expiresAt ?? now;
        await tx.billingOrder.update({ where: { id: order.id }, data: { state: 'paid', paidTransactionId: event.transactionId } });
        await tx.subscriptionEntitlement.update({ where: { id: order.entitlementId }, data: {
          state: 'active', startsAt, expiresAt: nextMonth(startsAt),
        } });
        await notify(tx, order.requestedBy, 'paymentSucceeded', `payment:${order.id}:paid`);
        await notify(tx, order.requestedBy, 'subscriptionActivated', `payment:${order.id}:access`);
      } else if (event.state === 'refunded' || event.state === 'cancelled') {
        await tx.billingOrder.update({ where: { id: order.id }, data: { state: event.state } });
        await tx.subscriptionEntitlement.update({ where: { id: order.entitlementId }, data: { state: event.state, revokedAt: new Date() } });
        await notify(tx, order.requestedBy, 'paymentReversed', `payment:${order.id}:reversed`);
      } else if (order.state === 'pending' && event.state === 'failed') {
        await tx.billingOrder.update({ where: { id: order.id }, data: { state: 'failed' } });
        await tx.subscriptionEntitlement.update({ where: { id: order.entitlementId }, data: { state: 'failed' } });
        await notify(tx, order.requestedBy, 'paymentFailed', `payment:${order.id}:failed`);
      }
    });
  }
}
