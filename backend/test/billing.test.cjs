const assert = require('node:assert/strict');
const { createHmac, randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { BillingService, sandboxProvider } = require('../dist/billing/billing.service');
const { PaymobSandbox } = require('../dist/billing/paymob-sandbox');
const { Database } = require('../dist/database');
const { GooglePlaySandbox, nativeSandbox } = require('../dist/billing/native-store-providers');
const { NativeStoreBillingService } = require('../dist/billing/native-store.service');

const hmacSecret = 'local-synthetic-only';
const config = { region: 'egypt', secretKey: 'sk_test_synthetic', publicKey: 'pk_test_synthetic', hmacSecret,
  ownerId: 81, integrations: { USD: 71, EGP: 72 }, notificationUrl: new URL('https://index.example.test/api/v1/billing/paymob/processed'),
  returnUrl: new URL('https://index.example.test/#billing') };
const billingInput = { firstName: 'Synthetic', lastName: 'Billing', phone: '+12025550199', street: 'Test Street',
  building: '1', apartment: '2', floor: '1', city: 'Test City', state: 'Test State', country: 'US' };

function callback(order, transaction, { amount = 1000, currency = 'USD', refund = false, owner = 81 } = {}) {
  const integration = currency === 'USD' ? 71 : 72;
  const timestamp = '2026-12-03T10:00:00';
  const raw = `${amount}${timestamp}${currency}falsefalse${transaction}${integration}truefalsefalse${refund}truefalse${order}${owner}false0000MasterCardcardtrue`;
  const signature = createHmac('sha512', hmacSecret).update(raw).digest('hex');
  return { signature, body: { type: 'TRANSACTION', obj: { amount_cents: amount, created_at: timestamp,
    currency, error_occured: false, has_parent_transaction: false, id: transaction, integration_id: integration,
    is_3d_secure: true, is_auth: false, is_capture: false, is_refunded: refund, is_standalone_payment: true,
    is_voided: false, order: { id: order }, owner, pending: false,
    source_data: { pan: '0000', sub_type: 'MasterCard', type: 'card' }, success: true } } };
}

const code = expected => error => error.getResponse().errorCode === expected;

test('native Google Play sandbox verifies test purchase scope and binds a replay-safe entitlement to one organization', async () => {
  assert.equal(await nativeSandbox('google-play', { NODE_ENV: 'production', M7_NATIVE_SANDBOX: '1' }), undefined);
  assert.equal(await nativeSandbox('app-store', { NODE_ENV: 'development' }), undefined);
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/);
  const db = new Database({ databaseUrl });
  const billing = new NativeStoreBillingService(db);
  try {
    const account = await db.user.create({ data: { email: `${randomUUID()}@example.test`, name: 'Synthetic native billing owner', passwordHash: 'synthetic' } });
    const organizations = await Promise.all([1, 2].map(() => db.organization.create({ data: { name: 'Synthetic native supplier',
      commercialProfile: { create: { role: 'supplier', approvedAt: new Date() } }, memberships: { create: { userId: account.id, role: 'owner' } } } })));
    const [owner, unrelated] = organizations;
    const evidence = randomUUID();
    let status = 'SUBSCRIPTION_STATE_ACTIVE';
    let test = false;
    const verifier = new GooglePlaySandbox('monthly.synthetic', 'example.index.staging', async () => 'synthetic.scope.oauth-access-token', async url => {
      assert.match(url, /androidpublisher\.googleapis\.com\/.+\/purchases\/subscriptionsv2\/tokens\//);
      return Response.json({ ...(test ? { testPurchase: {} } : {}), startTime: new Date(Date.now() - 6000).toISOString(), subscriptionState: status,
        externalAccountIdentifiers: { obfuscatedExternalAccountId: verifier.account(owner.id) },
        lineItems: [{ productId: verifier.productId, expiryTime: new Date(Date.now() + 60000).toISOString() }] });
    });
    const body = { organizationId: owner.id, productId: verifier.productId, evidence };
    await assert.rejects(billing.verifyWith(account.id, 'google-play', body, verifier), code('STORE_PURCHASE_MISMATCH'));
    test = true;
    await assert.rejects(billing.verifyWith(account.id, 'google-play', { ...body, organizationId: unrelated.id }, verifier), code('STORE_PURCHASE_MISMATCH'));
    await Promise.all([1, 2, 3].map(() => billing.verifyWith(account.id, 'google-play', body, verifier)));
    const stored = await db.storePurchase.findMany({ where: { entitlement: { organizationId: owner.id } }, include: { entitlement: true } });
    assert.equal(stored.length, 1);
    assert.equal(stored[0].entitlement.state, 'active');
    assert.notEqual(stored[0].subscriptionHash, evidence);
    status = 'SUBSCRIPTION_STATE_EXPIRED';
    await billing.verifyWith(account.id, 'google-play', body, verifier);
    assert.equal((await db.subscriptionEntitlement.findUniqueOrThrow({ where: { id: stored[0].entitlementId } })).state, 'expired');
  } finally { await db.$disconnect(); }
});

test('sandbox callback rejects bad signature and wrong signed account', () => {
  const adapter = new PaymobSandbox(config);
  assert.equal(sandboxProvider({ NODE_ENV: 'production', M7_PAYMOB_SANDBOX: '1' }), undefined);
  assert.equal(sandboxProvider({ NODE_ENV: 'development' }), undefined);
  const event = callback(11, 22);
  assert.throws(() => adapter.verifyNotification(event.body, 'e'.repeat(128)), code('INVALID_PAYMENT_SIGNATURE'));
  const foreign = callback(11, 22, { owner: 91 });
  assert.throws(() => adapter.verifyNotification(foreign.body, foreign.signature), code('UNEXPECTED_PAYMENT_ACCOUNT'));
  assert.equal(adapter.verifyNotification(event.body, event.signature).state, 'paid');
});

test('verified synthetic checkout and duplicate/refund callbacks update exactly one entitlement', async () => {
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/);
  const db = new Database({ databaseUrl });
  const service = new BillingService(db);
  const providerOrder = Number(Date.now());
  const paymentId = providerOrder + 1;
  let calls = 0;
  const provider = new PaymobSandbox(config, async (url, init) => {
    calls++;
    assert.equal(url, 'https://accept.paymob.com/v1/intention/');
    const request = JSON.parse(init.body);
    assert.equal(request.amount, 1000);
    assert.equal(request.currency, 'USD');
    return Response.json({ intention_order_id: providerOrder + (calls - 1) * 20, client_secret: 'synthetic-checkout-secret' });
  });
  try {
    const account = await db.user.create({ data: { email: `${randomUUID()}@example.test`, name: 'Synthetic billing owner', passwordHash: 'synthetic' } });
    const org = await db.organization.create({ data: { name: 'Synthetic billing supplier', commercialProfile: { create: {
      role: 'supplier', approvedAt: new Date(),
    } }, memberships: { create: { userId: account.id, role: 'owner' } } } });
    const id = randomUUID();
    const result = await service.checkout(account.id, org.id, { id, billing: billingInput }, provider);
    assert.equal(new URL(result.checkoutUrl).origin, 'https://accept.paymob.com');
    assert.equal((await service.history(account.id, org.id)).data[0].state, 'pending');
    await assert.rejects(service.receipt(account.id, org.id, id), code('RECEIPT_UNAVAILABLE'));
    await assert.rejects(service.checkout(account.id, org.id, { id, billing: billingInput }, provider), code('CHECKOUT_ALREADY_REQUESTED'));
    assert.equal(calls, 1);

    for (const terms of [{ amount: 1001 }, { currency: 'EGP' }]) {
      const mismatched = callback(providerOrder, paymentId, terms);
      await assert.rejects(service.processed(provider, mismatched.body, mismatched.signature), code('PAYMENT_TERMS_MISMATCH'));
    }
    const paid = callback(providerOrder, paymentId);
    await Promise.all(Array.from({ length: 3 }, () => service.processed(provider, paid.body, paid.signature)));
    const initial = await db.billingOrder.findUniqueOrThrow({ where: { id }, include: { entitlement: true, events: true } });
    assert.equal(initial.state, 'paid');
    assert.equal(initial.entitlement.state, 'active');
    assert.equal(initial.events.length, 1);
    assert.ok(initial.entitlement.expiresAt > initial.entitlement.startsAt);
    assert.equal(await db.userNotification.count({ where: { userId: account.id } }), 2);
    const receipt = (await service.receipt(account.id, org.id, id)).toString('utf8');
    assert.match(receipt, /"payment_status","paid"/);
    assert.match(receipt, /"original_amount_minor","1000"/);
    assert.doesNotMatch(receipt, /@example.test|checkout-secret/);
    await assert.rejects(service.receipt(randomUUID(), org.id, id), code('RECEIPT_UNAVAILABLE'));

    const refund = callback(providerOrder, paymentId, { refund: true });
    await service.processed(provider, refund.body, refund.signature);
    await service.processed(provider, paid.body, paid.signature);
    const after = await db.billingOrder.findUniqueOrThrow({ where: { id }, include: { entitlement: true, events: true } });
    assert.equal(after.state, 'refunded');
    assert.equal(after.entitlement.state, 'refunded');
    assert.ok(after.entitlement.revokedAt);
    assert.equal(after.events.length, 2);
    assert.equal(await db.userNotification.count({ where: { userId: account.id } }), 3);
    assert.match((await service.receipt(account.id, org.id, id)).toString('utf8'), /"payment_status","refunded"/);

    const firstRenewal = randomUUID();
    await service.checkout(account.id, org.id, { id: firstRenewal, billing: billingInput }, provider);
    const renewal = callback(providerOrder + 20, paymentId + 20);
    await service.processed(provider, renewal.body, renewal.signature);
    const secondRenewal = randomUUID();
    await service.checkout(account.id, org.id, { id: secondRenewal, billing: billingInput }, provider);
    const prepaid = callback(providerOrder + 40, paymentId + 40);
    await service.processed(provider, prepaid.body, prepaid.signature);
    const [prior, next] = await Promise.all([firstRenewal, secondRenewal].map(orderId =>
      db.billingOrder.findUniqueOrThrow({ where: { id: orderId }, include: { entitlement: true } })));
    assert.equal(next.entitlement.startsAt.getTime(), prior.entitlement.expiresAt.getTime());
  } finally {
    await db.$disconnect();
  }
});
