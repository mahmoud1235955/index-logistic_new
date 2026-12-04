import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { fail } from '../identity/security';
import type { CheckoutOrder, PaymentProvider, VerifiedPayment } from './payment-provider';

const hosts = { egypt: 'accept.paymob.com', oman: 'oman.paymob.com', saudi: 'ksa.paymob.com', uae: 'uae.paymob.com' } as const;
const id = z.number().int().positive().safe();
const currency = z.string().regex(/^[A-Z]{3}$/);
const transaction = z.object({
  amount_cents: id, created_at: z.string().min(1).max(50), currency, error_occured: z.boolean(),
  has_parent_transaction: z.boolean(), id, integration_id: id, is_3d_secure: z.boolean(),
  is_auth: z.boolean(), is_capture: z.boolean(), is_refunded: z.boolean(),
  is_standalone_payment: z.boolean(), is_voided: z.boolean(), order: z.object({ id }), owner: id,
  pending: z.boolean(), source_data: z.object({ pan: z.string().max(50).nullish(),
    sub_type: z.string().max(50).nullish(), type: z.string().max(50).nullish() }), success: z.boolean(),
});
const processed = z.object({ type: z.literal('TRANSACTION'), obj: transaction });
const intention = z.object({ intention_order_id: id, client_secret: z.string().min(1).max(1000) });

export interface PaymobSandboxConfig {
  region: keyof typeof hosts;
  secretKey: string;
  publicKey: string;
  hmacSecret: string;
  apiKey?: string;
  ownerId: number;
  integrations: Readonly<Record<string, number>>;
  notificationUrl: URL;
  returnUrl: URL;
}

export class PaymobSandbox implements PaymentProvider {
  readonly name = 'paymob-sandbox';
  private readonly origin: string;

  constructor(private readonly config: PaymobSandboxConfig, private readonly transport = fetch) {
    if (!hosts[config.region] || !/^sk_test_\S+$/.test(config.secretKey) ||
      !/^pk_test_\S+$/.test(config.publicKey) || !config.hmacSecret || !id.safeParse(config.ownerId).success ||
      ![config.notificationUrl, config.returnUrl].every(url => url.protocol === 'https:' && !url.username && !url.password)) {
      throw new Error('Valid sandbox-only Paymob configuration is required');
    }
    this.origin = `https://${hosts[config.region]}`;
  }

  async createCheckout(order: CheckoutOrder) {
    const integration = this.config.integrations[order.currency];
    if (!currency.safeParse(order.currency).success || !id.safeParse(integration).success || !id.safeParse(order.amountMinor).success) {
      fail(400, 'UNSUPPORTED_BILLING_TERMS');
    }
    const billing = order.billing;
    let response: Response;
    try {
      response = await this.transport(`${this.origin}/v1/intention/`, {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
        headers: { Authorization: `Token ${this.config.secretKey}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ amount: order.amountMinor, currency: order.currency, payment_methods: [integration],
          items: [{ name: 'Index Logistics monthly supplier access', amount: order.amountMinor, quantity: 1 }],
          special_reference: order.id, expiration: 1800,
          notification_url: this.config.notificationUrl.href, redirection_url: this.config.returnUrl.href,
          billing_data: { first_name: billing.firstName, last_name: billing.lastName, email: billing.email,
            phone_number: billing.phone, street: billing.street, building: billing.building, apartment: billing.apartment,
            floor: billing.floor, city: billing.city, state: billing.state, country: billing.country },
        }),
      });
    } catch {
      fail(503, 'PAYMENT_PROVIDER_UNAVAILABLE');
    }
    const body = response.ok ? await response.json().catch(() => null) : null;
    const result = intention.safeParse(body);
    if (!result.success) fail(503, 'PAYMENT_PROVIDER_UNAVAILABLE');
    const checkoutUrl = new URL('/unifiedcheckout/', this.origin);
    checkoutUrl.searchParams.set('publicKey', this.config.publicKey);
    checkoutUrl.searchParams.set('clientSecret', result.data.client_secret);
    return { providerOrderId: String(result.data.intention_order_id), checkoutUrl };
  }

  verifyNotification(body: unknown, signature: unknown): VerifiedPayment {
    const result = processed.safeParse(body);
    if (!result.success || typeof signature !== 'string' || !/^[a-f0-9]{128}$/i.test(signature)) {
      fail(401, 'INVALID_PAYMENT_SIGNATURE');
    }
    const tx = result.data.obj;
    // Paymob's processed-transaction field sequence is fixed and includes only these fields.
    const canonical = [tx.amount_cents, tx.created_at, tx.currency, tx.error_occured, tx.has_parent_transaction,
      tx.id, tx.integration_id, tx.is_3d_secure, tx.is_auth, tx.is_capture, tx.is_refunded, tx.is_standalone_payment,
      tx.is_voided, tx.order.id, tx.owner, tx.pending, tx.source_data.pan, tx.source_data.sub_type,
      tx.source_data.type, tx.success].join('');
    const expected = createHmac('sha512', this.config.hmacSecret).update(canonical).digest();
    if (!timingSafeEqual(expected, Buffer.from(signature, 'hex'))) fail(401, 'INVALID_PAYMENT_SIGNATURE');
    return this.normalize(tx);
  }

  async inquire(providerOrderId: string) {
    if (!this.config.apiKey) fail(503, 'PAYMENT_RECONCILIATION_DISABLED');
    const auth = z.object({ token: z.string().min(1).max(3000) }).safeParse(await this.post('/api/auth/tokens', { api_key: this.config.apiKey }));
    if (!auth.success) fail(503, 'PAYMENT_PROVIDER_UNAVAILABLE');
    const result = transaction.safeParse(await this.post('/api/ecommerce/orders/transaction_inquiry', {
      auth_token: auth.data.token, order_id: providerOrderId,
    }));
    if (!result.success || String(result.data.order.id) !== providerOrderId) fail(422, 'PAYMENT_RECONCILIATION_REQUIRED');
    return this.normalize(result.data);
  }

  private async post(path: string, body: Record<string, string>) {
    const response = await this.transport(`${this.origin}${path}`, { method: 'POST', redirect: 'error',
      headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(10000),
    }).catch(() => null);
    if (!response?.ok) fail(503, 'PAYMENT_PROVIDER_UNAVAILABLE');
    return response.json().catch(() => null);
  }

  private normalize(tx: z.infer<typeof transaction>): VerifiedPayment {
    if (tx.owner !== this.config.ownerId || tx.integration_id !== this.config.integrations[tx.currency]) {
      fail(403, 'UNEXPECTED_PAYMENT_ACCOUNT');
    }
    // Handle original charge updates. Child transactions require reconciliation against the original payment.
    const state = tx.pending ? 'pending' : tx.is_refunded ? 'refunded' : tx.is_voided ? 'cancelled'
      : !tx.success || tx.error_occured ? 'failed' : tx.is_standalone_payment && !tx.is_auth ? 'paid' : 'pending';
    if (tx.has_parent_transaction || tx.is_capture) fail(422, 'PAYMENT_RECONCILIATION_REQUIRED');
    return { providerOrderId: String(tx.order.id), transactionId: String(tx.id), currency: tx.currency,
      amountMinor: tx.amount_cents, integrationId: tx.integration_id, state };
  }
}
