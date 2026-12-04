const assert = require('node:assert/strict');
const { createHash, randomBytes, randomUUID } = require('node:crypto');
const { spawn } = require('node:child_process');
const { test } = require('node:test');
const { Database } = require('../dist/database');
const { NotificationsService } = require('../dist/notifications/notifications.module');
const { NotificationTemplatesController } = require('../dist/notifications/notification-templates.controller');
const { FcmPushDelivery } = require('../dist/notifications/delivery.service');
const { notifyOpportunity } = require('../dist/notifications/opportunities');
const { openPrivate } = require('../dist/identity/private-content');

const errorCode = code => error => error.getResponse().errorCode === code;

test('HTTP notification and receipt responses enforce tenant isolation and prohibit caching', async () => {
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/);
  const db = new Database({ databaseUrl });
  const port = 3117;
  const server = spawn(process.execPath, ['dist/main.js'], { windowsHide: true, stdio: 'ignore',
    env: { ...process.env, NODE_ENV: 'development', PORT: String(port), M7_PAYMOB_SANDBOX: '0', M7_NATIVE_SANDBOX: '0', M7_TEST_DELIVERY: '0',
      M7_DEVICE_REGISTRATION: '1', M6_KEY_FILE: '', M6_KEY: randomBytes(32).toString('base64') } });
  const base = `http://127.0.0.1:${port}/api/v1/`;
  const request = (route, actor, method = 'GET', body) => fetch(base + route, { method, signal: AbortSignal.timeout(6000),
    headers: { ...(actor ? { authorization: 'Bearer ' + actor.token } : {}), ...(body ? { 'content-type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : undefined });
  async function account() {
    const user = await db.user.create({ data: { email: `${randomUUID()}@example.test`, name: 'Synthetic HTTP user',
      passwordHash: 'synthetic' } });
    const token = randomBytes(32).toString('base64url');
    await db.session.create({ data: { userId: user.id, accessHash: createHash('sha256').update(token).digest('hex'),
      accessExpiresAt: new Date(Date.now() + 120_000), expiresAt: new Date(Date.now() + 120_000) } });
    return { user, token };
  }
  try {
    let ready = false;
    const deadline = Date.now() + 60_000;
    while (!ready && Date.now() < deadline) {
      if (server.exitCode !== null) throw new Error(`Staging API exited during startup (${server.exitCode})`);
      ready = (await request('health/ready').catch(() => null))?.ok === true;
      if (!ready) await new Promise(resolve => setTimeout(resolve, 400));
    }
    assert.equal(ready, true);
    const [owner, outsider] = await Promise.all([account(), account()]);
    await db.userNotification.create({ data: { userId: owner.user.id, kind: 'conversationLocked', eventKey: 'synthetic:private:' + randomUUID() } });
    assert.equal((await request('notifications/stream')).status, 401);
    assert.equal((await (await request('notifications', outsider)).json()).unread, 0);
    const stream = await request('notifications/stream', owner);
    assert.equal(stream.status, 200);
    const reader = stream.body.getReader();
    try {
      let frames = '';
      while (!frames.includes('"unread":1')) {
        const chunk = await reader.read();
        if (chunk.done) break;
        frames += Buffer.from(chunk.value).toString('utf8');
      }
      assert.match(frames, /"unread":1/);
      assert.doesNotMatch(frames, /private|conversationLocked/);
    } finally { await reader.cancel(); }
    const token = randomUUID();
    const registration = await request('notifications/devices', owner, 'POST', { platform: 'android', token });
    assert.equal(registration.status, 201);
    const { id: device } = await registration.json();
    assert.equal((await request(`notifications/devices/${device}/token`, outsider, 'PUT', { previousToken: token, token: randomUUID() })).status, 404);
    assert.equal((await request(`notifications/devices/${device}/token`, owner, 'PUT', { previousToken: token, token: randomUUID() })).status, 200);
    assert.equal((await request(`notifications/devices/${device}/revoke`, owner, 'POST', {})).status, 204);
    const org = await db.organization.create({ data: { name: 'Synthetic receipt organization', memberships: { create: { userId: owner.user.id, role: 'owner' } } } });
    const order = await db.billingOrder.create({ data: { id: randomUUID(), organizationId: org.id, requestedBy: owner.user.id,
      provider: 'paymob-sandbox', state: 'paid', paidTransactionId: randomUUID(), entitlement: { create: { organizationId: org.id,
        planId: 'supplier-monthly', currency: 'USD', monthlyMinor: 1000 } } } });
    await db.billingEvent.create({ data: { orderId: order.id, providerTransactionId: order.paidTransactionId, state: 'paid' } });
    const receipt = `billing/organizations/${org.id}/receipts/${order.id}`;
    assert.equal((await request(receipt, outsider, 'POST', {})).status, 404);
    const downloaded = await request(receipt, owner, 'POST', {});
    assert.equal(downloaded.status, 200);
    assert.match(downloaded.headers.get('cache-control'), /no-store/);
    assert.match(downloaded.headers.get('content-disposition'), /attachment.*\.csv/);
    assert.match(await downloaded.text(), /"payment_status","paid"/);
    assert.equal((await (await request('billing/native/google-play', owner)).json()).enabled, false);
    assert.equal((await request('billing/native/app-store/verify', owner, 'POST', {})).status, 503);
  } finally {
    server.kill();
    await db.$disconnect();
  }
});

test('FCM adapter routes generic notifications for Android, iOS and web', async () => {
  const requests = [];
  const push = new FcmPushDelivery('index-synthetic', async () => 'token.synthetic.only.test-value', async (url, request) => {
    requests.push({ url, message: JSON.parse(request.body).message });
    return Response.json({ name: 'synthetic-message' });
  });
  for (const platform of ['android', 'ios', 'web']) await push.send('synthetic-installation-token', 'opaque-delivery', platform, 'ar');
  assert.ok(requests.every(({ url, message }) => url === 'https://fcm.googleapis.com/v1/projects/index-synthetic/messages:send' &&
    message.notification.body === 'افتح التطبيق لعرض إشعار جديد.' && message.data === undefined));
  assert.equal(requests[0].message.android.notification.tag, 'opaque-delivery');
  assert.equal(requests[1].message.apns.headers['apns-collapse-id'], 'opaque-delivery');
  assert.equal(requests[2].message.webpush.notification.tag, 'opaque-delivery');
});

test('device rotation, opportunity limits and template revisions work on isolated PostgreSQL', async () => {
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/);
  const db = new Database({ databaseUrl });
  const service = new NotificationsService(db);
  const environment = { M7_DEVICE_REGISTRATION: process.env.M7_DEVICE_REGISTRATION,
    M6_KEY: process.env.M6_KEY, M6_KEY_FILE: process.env.M6_KEY_FILE };
  process.env.M7_DEVICE_REGISTRATION = '1';
  process.env.M6_KEY = randomBytes(32).toString('base64');
  delete process.env.M6_KEY_FILE;
  const user = name => db.user.create({ data: { email: `${randomUUID()}@example.test`, name, passwordHash: 'synthetic', emailVerifiedAt: new Date() } });
  try {
    const recipient = await user('Synthetic recipient');
    const other = await user('Synthetic outsider');
    const firstToken = randomUUID();
    const nextToken = randomUUID();
    const device = await service.register(recipient.id, { platform: 'web', token: firstToken });
    assert.deepEqual(await service.register(recipient.id, { platform: 'web', token: firstToken }), device);
    await assert.rejects(service.refreshDevice(other.id, device.id, { previousToken: firstToken, token: nextToken }), errorCode('DEVICE_REGISTRATION_UNAVAILABLE'));
    await assert.rejects(service.refreshDevice(recipient.id, device.id, { previousToken: randomUUID(), token: nextToken }), errorCode('DEVICE_TOKEN_CHANGED'));
    assert.deepEqual(await service.refreshDevice(recipient.id, device.id, { previousToken: firstToken, token: nextToken }), device);
    const persisted = await db.notificationDevice.findUniqueOrThrow({ where: { id: device.id } });
    assert.equal(openPrivate(persisted.tokenCiphertext, `notification-device:${recipient.id}:${persisted.tokenHash}`).toString(), nextToken);
    assert.doesNotMatch(JSON.stringify(await service.devices(recipient.id)), /tokenHash|tokenCiphertext/);
    await service.revoke(other.id, device.id);
    assert.equal((await service.devices(recipient.id)).data.length, 1);
    await service.revoke(recipient.id, device.id);
    assert.equal((await service.devices(recipient.id)).data.length, 0);

    const org = await db.organization.create({ data: { name: 'Synthetic opportunity publisher' } });
    await assert.rejects(service.updatePreferences(recipient.id, { email: false, push: false, opportunities: true }), errorCode('OPPORTUNITY_FILTER_REQUIRED'));
    await service.updatePreferences(recipient.id, { email: false, push: false, opportunities: true, opportunitySector: 'SEC-01' });
    await service.updatePreferences(other.id, { email: false, push: false, opportunities: true, opportunitySector: 'SEC-02' });
    const opportunity = { kind: 'opportunity', sectorId: 'SEC-01', countryCode: null };
    await Promise.all(Array.from({ length: 5 }, () => db.$transaction(tx =>
      notifyOpportunity(tx, { ...opportunity, id: randomUUID() }, org.id))));
    assert.equal((await service.list(recipient.id)).data.filter(row => row.kind === 'opportunity').length, 3);
    assert.equal((await service.list(other.id)).data.length, 0);

    const staff = await user('Synthetic template administrator');
    await db.user.update({ where: { id: staff.id }, data: { billingAdministrator: true } });
    const templates = new NotificationTemplatesController(db, { identifyStaff: async (userId, mfa) => {
      assert.equal(mfa, true); return { userId };
    } });
    const current = await db.notificationTemplate.findUnique({ where: { kind: 'opportunity' } });
    const content = { revision: current?.revision ?? 0, titleEn: 'A new opportunity', bodyEn: 'Open the marketplace to browse.',
      titleAr: 'فرصة جديدة', bodyAr: 'افتح السوق لتصفح الفرص.' };
    await assert.rejects(templates.save(other.id, 'opportunity', content), errorCode('NOTIFICATION_TEMPLATE_ADMIN_REQUIRED'));
    await assert.rejects(templates.save(staff.id, 'opportunity', { ...content, bodyEn: 'Contact test@example.test' }), errorCode('INVALID_INPUT'));
    await templates.save(staff.id, 'opportunity', content);
    await assert.rejects(templates.save(staff.id, 'opportunity', content), errorCode('NOTIFICATION_TEMPLATE_CHANGED'));
    assert.equal((await templates.history(staff.id, 'opportunity')).data[0].actorId, staff.id);
    assert.equal((await service.list(recipient.id)).data[0].template.titleAr, content.titleAr);
  } finally {
    for (const [key, value] of Object.entries(environment)) {
      if (value === undefined) delete process.env[key]; else process.env[key] = value;
    }
    await db.$disconnect();
  }
});
