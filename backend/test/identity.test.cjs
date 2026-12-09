const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const { spawnSync } = require('node:child_process');
const { randomUUID, randomBytes, createHash } = require('node:crypto');
const { once } = require('node:events');
const { setTimeout: wait } = require('node:timers/promises');
const { test } = require('node:test');
const { Client } = require('pg');

const mail = 'http://127.0.0.1:8025/api/v1';
const runId = randomUUID();
const users = ['owner', 'member', 'outsider'].map(role => `${role}-${runId}@example.test`);
const initialPassword = 'Local-test-password-1';
const replacementPassword = 'Local-test-password-2';
const port = Number(process.env.B2_TEST_PORT || 3102);

test('local Mailpit retries transient failures with the same challenge', async () => {
  const { sendLocalChallenge } = require('../dist/identity/challenge-mail');
  const message = { to: 'fixture@example.test', subject: 'Test', text: 'Fixture code' };
  for (const first of [
    async () => { throw new DOMException('Timed out', 'TimeoutError'); },
    async () => new Response(null, { status: 503 }),
    async () => Response.json({ ID: '' }),
  ]) {
    const requests = [];
    await sendLocalChallenge(message, async (url, options) => {
      requests.push({ url, body: options.body });
      return requests.length === 1 ? first() : Response.json({ ID: 'fixture-ack' });
    });
    assert.equal(requests.length, 2);
    assert.deepEqual(requests[0], requests[1]);
  }
  let rejected = 0;
  await assert.rejects(sendLocalChallenge(message, async () => {
    rejected++;
    return new Response(null, { status: 400 });
  }));
  assert.equal(rejected, 1);
});

test('M3 consent, tenant isolation, private messaging and independent appeals', async t => {
  const connection = new URL(process.env.DATABASE_URL);
  const isolated = 'index_community_test_' + randomUUID().replaceAll('-', '');
  const root = new Client({ connectionString: connection.href });
  await root.connect();
  try { await root.query(`CREATE DATABASE "${isolated}"`); }
  catch (error) { await root.end(); throw error; }
  connection.pathname = '/' + isolated;
  const db = new Client({ connectionString: connection.href });
  let running;
  t.after(async () => {
    try {
      if (running) await running.stop();
      await db.end();
      await root.query(`DROP DATABASE "${isolated}"`);
    } finally { await root.end(); }
  });
  const leopardReviewerId = randomUUID();
  const env = { DATABASE_URL: connection.href, LEOPARD_REVIEWER_IDS: leopardReviewerId };
  const migration = spawnSync(process.execPath, ['node_modules/prisma/build/index.js', 'migrate', 'deploy'], {
    env: { ...process.env, ...env }, stdio: 'ignore', timeout: 90_000,
  });
  assert.equal(migration.status, 0, 'Disposable community database migration');
  await db.connect();
  running = await startServer(port + 8, env);
  const call = (method, path, status, body, token) => running.request(method, '/community' + path, status, body, token);
  const hash = await require('../dist/identity/security').passwordHash(initialPassword);
  const actors = {};
  for (const role of ['owner', 'recipient', 'outsider', 'moderator', 'appeal']) {
    const id = role === 'moderator' ? leopardReviewerId : randomUUID();
    const email = role + '@example.test';
    await db.query(`INSERT INTO "User" (id,email,name,"passwordHash","emailVerifiedAt","communityModerator","communityAppealReviewer")
      VALUES ($1,$2,$3,$4,now(),$5,$6)`, [id,email,role,hash,role === 'moderator',['moderator','appeal'].includes(role)]);
    actors[role] = { id, token: (await running.request('POST', '/auth/login', 200, { email, password: initialPassword })).accessToken };
  }
  const { owner, recipient, outsider, moderator, appeal } = actors;
  const organizationId = randomUUID();
  await db.query('INSERT INTO "Organization" (id,name) VALUES ($1,$2)', [organizationId,'Local fixture']);
  await db.query(`INSERT INTO "Membership" ("organizationId","userId",role) VALUES ($1,$2,'owner')`, [organizationId,owner.id]);
  const consent = { version: 'm3-local-v1', posting: true, contact: true };
  const post = { organizationId, kind: 'job', title: 'Test role', description: 'A disposable test fixture',
    workMode: 'remote', product: 'Synthetic planning', expiresAt: new Date(Date.now() + 86_400_000).toISOString() };
  await call('POST','/posts',401,post);
  await call('POST','/posts',403,post,owner.token);
  for (const actor of [owner,recipient,outsider]) await call('PUT','/consent',200,consent,actor.token);
  await call('POST','/posts',404,post,outsider.token);
  const { id } = await call('POST','/posts',201,post,owner.token);
  const publicRows = await call('GET','/posts?kind=job&product=Planning',200);
  assert.deepEqual(publicRows.data.map(row => row.id), [id]);
  assert.deepEqual(publicRows.data[0].matchedBy, ['product']);
  assert.equal(publicRows.data[0].organizationId, undefined);
  assert.equal(publicRows.data[0].authorId, undefined);
  const pending = await call('POST',`/posts/${id}/contact`,201,{},recipient.token);
  const contact = '/contacts/' + pending.id;
  await call('POST',contact + '/response',403,{ accept: true },recipient.token);
  await call('POST',contact + '/messages',403,{ text: 'Pending' },recipient.token);
  await call('POST',contact + '/response',200,{ accept: true },owner.token);
  const message = await call('POST',contact + '/messages',201,{ text: 'Participant-only fixture' },owner.token);
  await call('GET',contact + '/messages',404,undefined,outsider.token);
  assert.equal((await call('GET',contact + '/messages',200,undefined,recipient.token)).data[0].id, message.id);
  await call('POST',contact + '/block',204,{},recipient.token);
  await call('GET',contact + '/messages',404,undefined,recipient.token);
  await call('POST',`/posts/${id}/contact`,404,{},recipient.token);
  const report = { targetType: 'message', targetId: message.id, reason: 'harassment' };
  await call('POST','/reports',404,report,outsider.token);
  const filed = await call('POST','/reports',201,report,recipient.token);
  assert.equal(filed.snapshot, undefined);
  await call('GET','/review/reports/' + filed.id,403,undefined,outsider.token);
  const evidence = await call('GET','/review/reports/' + filed.id,200,undefined,moderator.token);
  assert.equal(evidence.snapshot.text, 'Participant-only fixture');
  assert.match(evidence.snapshotHash, /^[0-9a-f]{64}$/);
  await assert.rejects(db.query('UPDATE "CommunityReport" SET snapshot=$1 WHERE id=$2', ['{}',filed.id]), /immutable/u);
  await assert.rejects(db.query('DELETE FROM "CommunityReportEvent" WHERE "reportId"=$1', [filed.id]));
  const decision = '/review/' + filed.id + '/decision';
  await call('POST',decision,200,{ action: 'hide' },moderator.token);
  const ownerReports = await call('GET','/reports',200,undefined,owner.token);
  assert.equal(ownerReports.data[0].canAppeal,true);
  await call('POST','/reports/' + filed.id + '/appeal',200,{},owner.token);
  await call('POST',decision,403,{ action: 'overturn' },moderator.token);
  await call('POST',decision,200,{ action: 'overturn' },appeal.token);
  await call('PUT','/consent',200,{ ...consent,posting: false },owner.token);
  await call('PUT','/consent',200,consent,owner.token);
  assert.deepEqual((await call('GET','/posts',200)).data, []);
  const locked = await startServer(port + 9, { ...env,NODE_ENV: 'production' });
  try {
    await locked.request('GET','/community/posts',503);
    await locked.request('GET','/freight-organizations',503);
    await locked.request('GET','/leopard/admin/requests',503);
    await locked.request('POST','/calculators/customs',503,{});
    await locked.request('GET','/claim-evidence/assigned',503);
    const pendingEmail = 'pending-production-gate@example.test';
    const absentEmail = 'absent-production-gate@example.test';
    await db.query('INSERT INTO "User"(id,email,name,"passwordHash") VALUES($1,$2,$3,$4)',
      [randomUUID(), pendingEmail, 'Gate fixture', hash]);
    const snapshot = async () => (await db.query(`SELECT
      (SELECT jsonb_agg(to_jsonb(u) ORDER BY u.email) FROM "User" u WHERE u.email = ANY($1::text[])) AS users,
      (SELECT count(*)::int FROM "EmailChallenge") AS challenges`,
      [['owner@example.test', pendingEmail, absentEmail]])).rows[0];
    const before = await snapshot();
    for (const email of ['owner@example.test', pendingEmail, absentEmail]) {
      const register = await locked.request('POST','/auth/register',503,{ email, name: 'Gate fixture', password: initialPassword });
      const reset = await locked.request('POST','/auth/forgot-password',503,{ email });
      assert.equal(register.errorCode,'EMAIL_UNAVAILABLE');
      assert.equal(reset.errorCode,'EMAIL_UNAVAILABLE');
    }
    assert.deepEqual(await snapshot(), before);
  }
  finally { await locked.stop(); }

  await t.test('M4 freight drafts, scoped quotes and Leopard consent', async () => {
    const provider = await running.request('POST', '/organizations', 201, { name: 'Test provider A' }, recipient.token);
    const second = await running.request('POST', '/organizations', 201, { name: 'Test provider B' }, outsider.token);
    const scope = id => '/organizations/' + id + '/freight';
    const ownerPath = scope(organizationId);
    const { request } = running;
    const payload = { mode: 'sea', fields: { origin: 'Test origin', destination: 'Test destination', cargo: 'Disposable cargo fixture' },
      services: ['pickup'], packages: [{ type: 'carton', measure: 'centimetre', mass: 'kilogram',
        count: '2', length: '20', width: '20', height: '20', gross: '10' }] };
    await request('POST', ownerPath, 401, { payload });
    await request('POST', ownerPath, 404, { payload }, outsider.token);
    assert.equal((await request('GET', '/freight-organizations', 200, undefined, owner.token)).data[0].organization.id, organizationId);
    const created = await request('POST', ownerPath, 201, { payload: { fields: {}, packages: [], services: [] } }, owner.token);
    const item = ownerPath + '/' + created.id;
    const firstInbox = scope(provider.id) + '/' + created.id;
    const secondInbox = scope(second.id) + '/' + created.id;
    await request('GET', firstInbox, 404, undefined, recipient.token);
    await request('POST', item + '/submit', 400, { revision: 1, providerIds: [provider.id] }, owner.token);
    const saved = await request('PUT', item, 200, { revision: 1, payload }, owner.token);
    await request('PUT', item, 409, { revision: 1, payload }, owner.token);
    assert.deepEqual((await request('GET', item, 200, undefined, owner.token)).payload, payload);
    const submissions = await Promise.all([
      request('POST', item + '/submit', 200, { revision: saved.revision, providerIds: [provider.id, second.id] }, owner.token),
      request('POST', item + '/submit', 200, { revision: saved.revision, providerIds: [second.id, provider.id] }, owner.token),
    ]);
    assert.deepEqual(submissions[0], submissions[1]);
    assert.equal(submissions[0].revision, saved.revision + 1);
    await request('POST', item + '/submit', 409, { revision: saved.revision, providerIds: [provider.id] }, owner.token);
    await request('POST', firstInbox + '/submit', 404, { revision: saved.revision, providerIds: [provider.id, second.id] }, recipient.token);
    await request('GET', firstInbox, 404, undefined, moderator.token);
    const quote = { previousVersion: 0, amount: '91.0001', currency: 'USD', terms: 'Disposable quote fixture',
      validUntil: new Date(Date.now() + 86_400_000).toISOString() };
    await request('POST', item + '/quotes', 403, quote, owner.token);
    const v1 = await request('POST', firstInbox + '/quotes', 201, quote, recipient.token);
    assert.equal(v1.amount, '91.0001');
    await request('POST', firstInbox + '/quotes', 409, quote, recipient.token);
    await request('POST', firstInbox + '/quotes', 201, { ...quote, previousVersion: 1, amount: '91.0002' }, recipient.token);
    await request('POST', secondInbox + '/quotes', 201, { ...quote, currency: 'EGP' }, outsider.token);
    assert.equal((await request('GET', item, 200, undefined, owner.token)).quotes.length, 3);
    assert.equal((await request('GET', secondInbox, 200, undefined, outsider.token)).quotes.length, 1);
    await assert.rejects(db.query('DELETE FROM "FreightQuotation" WHERE "requestId"=$1', [created.id]), /append-only/u);
    await request('POST', item + '/close', 200, {}, owner.token);
    await request('POST', firstInbox + '/quotes', 409, { ...quote, previousVersion: 2 }, recipient.token);
    const leopard = await request('POST', ownerPath, 201, { payload, leopardService: 'sea' }, owner.token);
    const leopardPath = ownerPath + '/' + leopard.id;
    const inbox = '/leopard/admin/requests';
    await request('GET', inbox, 401);
    await request('GET', inbox, 403, undefined, owner.token);
    await request('GET', inbox, 403, undefined, moderator.token);
    const freshMfa = actor => db.query('UPDATE "Session" SET "staffMfaAt"=now() WHERE "accessHash"=$1',
      [createHash('sha256').update(actor.token).digest('hex')]);
    await freshMfa(appeal);
    await request('GET', inbox, 403, undefined, appeal.token);
    await freshMfa(moderator);
    assert.deepEqual((await request('GET', inbox, 200, undefined, moderator.token)).data, []);
    await request('POST', leopardPath + '/submit', 400, { revision: 1 }, owner.token);
    await request('POST', leopardPath + '/submit', 400, { revision: 1, providerIds: [provider.id], leopardConsent: 'leopard-local-v1' }, owner.token);
    await request('POST', leopardPath + '/submit', 200, { revision: 1, leopardConsent: 'leopard-local-v1' }, owner.token);
    assert.equal((await request('POST', leopardPath + '/submit', 200, { revision: 1, leopardConsent: 'leopard-local-v1' }, owner.token)).revision, 2);
    const leopardEvents = () => db.query(
      'SELECT revision, status, "actorId" FROM "LeopardRequestUpdate" WHERE "requestId"=$1 ORDER BY revision',
      [leopard.id],
    ).then(result => result.rows);
    const outboxEvents = () => db.query(
      'SELECT "eventKey", kind, "attemptCount", "deliveredAt" FROM "LeopardMockOutbox" WHERE "requestId"=$1 ORDER BY "eventKey"',
      [leopard.id],
    ).then(result => result.rows);
    assert.deepEqual(await leopardEvents(), [{ revision: 2, status: 'submitted', actorId: owner.id }]);
    assert.deepEqual(await outboxEvents(), []);
    assert.ok((await request('GET', leopardPath, 200, undefined, owner.token)).consentAt);
    await request('GET', scope(provider.id) + '/' + leopard.id, 404, undefined, recipient.token);
    assert.deepEqual((await request('GET', inbox, 200, undefined, moderator.token)).data, []);
    const approved = await request('POST', leopardPath + '/submit', 200,
      { revision: 2, leopardConsent: 'leopard-review-v2' }, owner.token);
    assert.deepEqual(await request('POST', leopardPath + '/submit', 200,
      { revision: 2, leopardConsent: 'leopard-review-v2' }, owner.token), approved);
    assert.equal(approved.revision, 3);
    assert.deepEqual(await leopardEvents(), [{ revision: 2, status: 'submitted', actorId: owner.id }]);
    const received = (await request('GET', inbox, 200, undefined, moderator.token)).data;
    assert.deepEqual(received.map(row => row.id), [leopard.id]);
    assert.deepEqual(received[0].payload, payload);
    assert.equal(received[0].consentBy, undefined);
    const statusPath = inbox + '/' + leopard.id + '/status';
    await request('POST', statusPath, 201, { revision: 3, status: 'informationRequested' }, moderator.token);
    await request('POST', statusPath, 409, { revision: 3, status: 'closed' }, moderator.token);
    assert.equal((await request('GET', leopardPath, 200, undefined, owner.token)).status, 'informationRequested');
    assert.equal((await request('PUT', leopardPath, 200, { revision: 4, payload }, owner.token)).status, 'reviewing');
    await request('POST', statusPath, 201, { revision: 5, status: 'closed' }, moderator.token);
    assert.equal((await request('GET', leopardPath, 200, undefined, owner.token)).status, 'closed');
    assert.deepEqual(await leopardEvents(), [
      { revision: 2, status: 'submitted', actorId: owner.id },
      { revision: 4, status: 'informationRequested', actorId: moderator.id },
      { revision: 5, status: 'reviewing', actorId: owner.id },
      { revision: 6, status: 'closed', actorId: moderator.id },
    ]);
    assert.deepEqual(await outboxEvents(), [
      { eventKey: 'customer', kind: 'customer', attemptCount: 0, deliveredAt: null },
      ...[3, 4, 5, 6].map(revision => ({
        eventKey: `rfq:${revision}`, kind: 'rfq', attemptCount: 0, deliveredAt: null,
      })),
    ]);
    const notifications = await db.query(`SELECT "userId", id FROM "UserNotification" WHERE kind='leopardRequestUpdate'`);
    assert.deepEqual(notifications.rows.map(row => row.userId), [owner.id, owner.id]);
    for (const row of notifications.rows) {
      assert.equal((await db.query('SELECT count(*)::int AS total FROM "NotificationDelivery" WHERE "notificationId"=$1', [row.id])).rows[0].total, 0);
    }
  });

  await t.test('M4 purchase requests match published offers by product and country', async () => {
    await db.query(`INSERT INTO "Country" (code,"nameAr","nameEn",published) VALUES ('XQ','Test','Test',true)`);
    const common = { organizationId, title: 'Disposable trade fixture', description: 'Local integration fixture',
      countryCode: 'XQ', product: 'Synthetic test product', expiresAt: new Date(Date.now() + 86_400_000).toISOString() };
    const purchase = { ...common, kind: 'purchase', tradeDirection: 'export', quantity: '24.5', unit: 'kg' };
    await call('POST','/posts',400,{ ...purchase, quantity: undefined },owner.token);
    const wanted = await call('POST','/posts',201,purchase,owner.token);
    const offer = await call('POST','/posts',201,{ ...common, kind: 'offer' },owner.token);
    assert.deepEqual((await call('GET','/posts?kind=purchase&tradeDirection=export',200)).data.map(row => row.id), [wanted.id]);
    assert.deepEqual((await call('GET','/posts?kind=offer&country=XQ&product=test%20product',200)).data.map(row => row.id), [offer.id]);
    assert.deepEqual((await call('GET','/posts?kind=offer&country=XA&product=test%20product',200)).data, []);
  });

  await t.test('M5 exact calculators reject missing, expired, ambiguous and revoked coverage', async () => {
    const { scopeHash } = require('../dist/calculators/calculator-rules');
    const asOf = '2026-11-28';
    const calc = (path, scope, extra = {}, status = 200, date = asOf) =>
      running.request('POST', '/calculators/' + path, status, { asOf: date, scope, ...extra });
    const tariff = { destination: 'XB', origin: 'XA', hs: '001234', currency: 'USD',
      basis: 'declaredCustomsValue', arrangement: 'unspecified' };
    const vehicle = { destination: 'XB', origin: 'XA', exportCountry: 'XA',
      category: 'passenger', fuel: 'petrol', condition: 'used', manufacturer: 'Fixture', model: 'Example',
      manufacturingYear: 2024, modelYear: 2024, engineCc: 1500, importer: 'company', use: 'commercial', regime: 'standard' };
    const freight = { origin: 'XA', destination: 'XB', transport: 'air', currency: 'USD', service: 'test-service' };
    const dg = { framework: 'imdg', mode: 'sea', jurisdiction: 'XA', operator: 'test-operator', classificationRef: 'fixture' };
    const cold = { jurisdiction: 'XA', commodity: 'fixture', packaging: 'fixture', form: 'fixture', protocol: 'fixture' };
    const cbam = { origin: 'XA', cnCode: '00123456', method: 'fixture', boundary: 'fixture' };
    const landed = { customsValue: '100.1', invoice: '100.1', additional: {
      origin: '0', freight: '0.11', insurance: '0', terminal: '0', clearance: '0', storageInspection: '0',
      inland: '0', bank: '0', other: '0',
    } };
    const seed = async (kind, scope, data, options = {}) => {
      const id = randomUUID();
      await db.query(`INSERT INTO "CalculatorRule"
        (id,kind,"scopeHash",scope,version,"effectiveFrom","effectiveThrough","sourceTitle","sourceUrl","sourceEdition","accessedAt","rightsReference","verifiedBy","verifiedAt",data)
        VALUES($1,$2,$3,$4,$5,$6,$7,'Disposable test fixture',$8,'fixture edition',(now() at time zone 'UTC')-interval '1 day','test-only rights',$9,
          CASE WHEN $10::boolean THEN NULL ELSE (now() at time zone 'UTC')-interval '10 minutes' END,$11)`,
      [id,kind,scopeHash(scope),scope,options.version ?? 'v1','2026-11-01',options.through ?? '2026-11-30',
        options.url ?? 'https://example.test/synthetic', options.pending ? null : moderator.id,
        options.pending ?? false,data]);
      return id;
    };
    const unavailableCases = [
      ['vehicle-eligibility',vehicle,{}], ['vehicle-customs',vehicle,{}],
      ['customs',tariff,{ customsValue: '0.1' }], ['landed-cost',tariff,landed], ['freight-cost',freight,{ grossKg: '0.1' }],
      ['dangerous-goods',dg,{}], ['cold-chain',cold,{ targetMinC: '-3',targetMaxC: '8' }], ['cbam',cbam,{ tonnes: '0.1' }],
    ];
    for (const args of unavailableCases) assert.equal((await calc(...args)).status, 'unavailable');
    await calc('customs', tariff, { customsValue: 0.1 }, 400);
    await calc('customs', tariff, { customsValue: '0.1' }, 400, '2026-02-30');
    await calc('cold-chain', cold, { targetMinC: '5',targetMaxC: '4' }, 400);
    await calc('dangerous-goods', { ...dg, mode: 'air' }, {}, 400);
    const rated = { duty: { status: 'rated', rate: '0.123456', basis: 'customsValue' },
      taxes: { status: 'rated', rate: '0.1', basis: 'customsValuePlusDuty' } };
    await seed('customs', tariff, rated, { version: 'pending', pending: true });
    assert.equal((await calc('customs', tariff, { customsValue: '0.1' })).status,'unavailable');
    const tariffId = await seed('customs', tariff, rated);
    const computed = await calc('customs', { ...tariff, hs: '0012.34' }, { customsValue: '0.123456' });
    assert.equal(computed.status, 'available', JSON.stringify(computed));
    assert.equal(computed.data.duty.amount,'0.015241383936');
    assert.equal(computed.data.taxes.amount,'0.0138697383936');
    assert.equal(computed.source.version,'v1');
    assert.equal(computed.source.verifiedBy,undefined);
    assert.equal((await calc('landed-cost', tariff, landed)).data.total,'123.81374016');
    assert.equal((await calc('customs', tariff, { customsValue: '1' },200,'2026-12-01')).status,'unavailable');
    await assert.rejects(db.query('UPDATE "CalculatorRule" SET version=$1 WHERE id=$2',['changed',tariffId]),/immutable/u);
    const conflict = await seed('customs',tariff,rated,{ version: 'v2' });
    assert.equal((await calc('customs', tariff, { customsValue: '1' })).reason,'AMBIGUOUS_VERIFIED_RULES');
    await db.query(`UPDATE "CalculatorRule" SET "revokedAt"=now() at time zone 'UTC' WHERE id=ANY($1::uuid[])`,[[tariffId,conflict]]);
    const partial = { duty: { status: 'exempt' }, taxes: { status: 'unknown' } };
    await seed('customs',tariff,partial,{ version: 'v3' });
    const missing = await calc('landed-cost',tariff,landed);
    assert.equal(missing.status,'partial');
    assert.equal(missing.data.duty.status,'exempt');
    assert.equal(missing.data.taxes.amount,null);
    assert.equal(missing.data.total,undefined);
    await seed('vehicleEligibility',vehicle,{ status: 'conditional', documents: ['originEvidence'], reason: { english: 'Test only', arabic: 'Test only' } });
    assert.equal((await calc('vehicle-eligibility',vehicle)).data.status,'conditional');
    assert.equal((await calc('vehicle-eligibility',{ ...vehicle, engineCc: 1501 })).status,'unavailable');
    await seed('vehicleCustoms',vehicle,{ valuation: ['purchase','freight'], charges: [
      { charge: 'duty', status: 'rated', rate: '0.123456', bases: ['customsValue'], dependencies: [] },
      { charge: 'development', status: 'exempt' },{ charge: 'schedule', status: 'notApplicable' },
      { charge: 'vat', status: 'unknown' },{ charge: 'other', status: 'zeroRated' },
    ] });
    const vehicleCustoms = await calc('vehicle-customs',vehicle);
    assert.equal(vehicleCustoms.status,'available',JSON.stringify(vehicleCustoms));
    assert.equal(vehicleCustoms.data.charges[0].rate,'0.123456');
    await seed('freight',freight,{ basis: 'grossKg', amount: '2.000001', minimum: '0.2', included: [], excluded: [] });
    assert.equal((await calc('freight-cost',freight)).reason,'MISSING_RATE_BASIS_INPUT');
    assert.equal((await calc('freight-cost',freight,{ grossKg: '0.1' })).data.amount,'0.2000001');
    await seed('dangerousGoods',dg,{ guidanceType: 'referenceOnly' });
    assert.equal((await calc('dangerous-goods',dg)).review,'needsSpecialistReview');
    await seed('coldChain',cold,{ minC: '-5.1', maxC: '4.000001' });
    assert.equal((await calc('cold-chain',cold,{ targetMinC: '-5.1',targetMaxC: '4.000001' })).data.rangeComparison,'withinReference');
    await seed('cbam',cbam,{ factor: '0.123456', unit: 'tCO2e/t', methodology: 'Test fixture' });
    const embedded = await calc('cbam',cbam,{ tonnes: '0.123456' });
    assert.equal(embedded.status,'partial');
    assert.equal(embedded.data.embeddedEmissionsTco2e,'0.015241383936');
    assert.equal(embedded.data.charge,undefined);
  });

  await t.test('M6 staff MFA and private evidence enforce quarantine, scope and retention', async t => {
    const { Secret, TOTP } = require('otpauth');
    const { createServer } = require('node:net');
    let scannerPort = process.env.M6_TEST_CLAMAV_PORT;
    if (!scannerPort) {
      const scanner = createServer(socket => {
        let bytes = Buffer.alloc(0);
        socket.on('data', data => {
          bytes = Buffer.concat([bytes, data]);
          if (bytes.length < 14 || !bytes.subarray(-4).equals(Buffer.alloc(4))) return;
          assert.equal(bytes.subarray(0, 10).toString(), 'zINSTREAM\0');
          socket.end(bytes.includes(Buffer.from('EICAR')) ? 'stream: TestFixture FOUND\0' : 'stream: OK\0');
        });
      }).listen(0, '127.0.0.1');
      await once(scanner,'listening');
      scannerPort = String(scanner.address().port);
      t.after(() => new Promise(resolve => scanner.close(resolve)));
    }
    const config = { ...env,M6_KEY: randomBytes(32).toString('base64'),M6_EVIDENCE_RETENTION_HOURS: '1',
      M6_CLAMAV_HOST: '127.0.0.1',M6_CLAMAV_PORT: scannerPort,M6_REPORT_RETENTION_HOURS: '1' };
    const secure = await startServer(port + 10, config);
    t.after(secure.stop);
    const { request } = secure;
    const officer = actors.appeal;
    const reviewer = actors.moderator;
    await db.query('UPDATE "User" SET "evidenceOfficer"=true WHERE id=$1',[officer.id]);
    await db.query('UPDATE "User" SET "claimReviewer"=true WHERE id=$1',[reviewer.id]);
    const login = (actor, status, staffCode) => request('POST','/auth/login',status,{
      email: (actor === officer ? 'appeal' : 'moderator') + '@example.test', password: initialPassword, staffCode,
    });
    const enroll = async actor => {
      const { secret } = await request('POST','/auth/staff-mfa/enroll',200,{ password: initialPassword },actor.token);
      const authenticator = new TOTP({ secret: Secret.fromBase32(secret) });
      const code = authenticator.generate({ timestamp: Date.now() - 30_000 });
      await request('POST','/auth/staff-mfa/confirm',204,{ code },actor.token);
      assert.equal((await login(actor,401)).errorCode,'STAFF_MFA_REQUIRED');
      assert.equal((await login(actor,401,code)).errorCode,'STAFF_MFA_INVALID');
      const current = await login(actor,200,authenticator.generate());
      return current.accessToken;
    };
    await request('POST','/auth/staff-mfa/enroll',403,{ password: initialPassword },recipient.token);
    const reviewerToken = await enroll(reviewer);
    const officerToken = await enroll(officer);
    assert.equal((await db.query('SELECT count(*)::int AS count FROM "StaffSecurityEvent"')).rows[0].count,6);
    await assert.rejects(db.query('DELETE FROM "StaffSecurityEvent"'));
    const companyId = randomUUID(), claimId = randomUUID();
    await db.query(`INSERT INTO "Company" (id,"organizationId","countryCode","nameAr","nameEn","normalizedName","activityAr","activityEn",source,"sourceReference",
      "reviewStatus","reviewedAt","reviewedBy","publicReviewReference",published)
      VALUES($1,$2,'XQ','Fixture','M6 fixture','m6 fixture','Fixture','Fixture','Fixture','Private','reviewed',now(),$3,'Fixture',true)`,
      [companyId,organizationId,reviewer.id]);
    await db.query(`INSERT INTO "CompanyClaim" (id,"companyId","applicantId","updatedAt",state)
      VALUES($1,$2,$3,now(),'needsEvidence')`, [claimId,companyId,recipient.id]);
    const uploadPath = '/claim-evidence/claims/' + claimId;
    const upload = async (content, expected, token, runningPort = port + 10) => {
      const form = new FormData();
      form.append('file',new Blob([content],{ type:'application/pdf' }),'private-fixture.pdf');
      const response = await fetch(`http://127.0.0.1:${runningPort}/api/v1${uploadPath}`,{
        method:'POST',body:form,headers: token ? { authorization:'Bearer ' + token } : {},signal:AbortSignal.timeout(10_000),
      });
      const data = await response.json();
      assert.equal(response.status,expected,JSON.stringify(data));
      return data;
    };
    const pdf = '%PDF-1.7\nLocal M6 verification fixture\n%%EOF';
    await upload(pdf,401);
    await upload('Wrong file type',415,recipient.token);
    await upload(pdf,404,outsider.token);
    const offline = await startServer(port + 11,{ ...config,M6_CLAMAV_PORT:'1' });
    try {
      const quarantined = await upload(pdf,201,recipient.token,port + 11);
      assert.equal(quarantined.status,'quarantined');
      await offline.request('POST',`/claim-evidence/${quarantined.id}/access`,409,{},recipient.token);
    } finally { await offline.stop(); }
    const uploaded = await upload(pdf,201,recipient.token);
    assert.equal(uploaded.status,'clean');
    assert.equal(uploaded.encryptedContent,undefined);
    const base = '/claim-evidence/' + uploaded.id;
    await request('POST',base + '/access',404,{},outsider.token);
    await request('POST',base + '/assign',403,{ officerId: reviewer.id },reviewerToken);
    await request('POST',base + '/assign',200,{ officerId: officer.id },reviewerToken);
    assert.equal((await request('GET','/claim-evidence/assigned',200,undefined,officerToken)).data[0].id,uploaded.id);
    await request('POST',base + '/verify',409,{ reference:'fixture-reviewed' },officerToken);
    const expiration = await request('POST',base + '/access',200,{},officerToken);
    const { digest } = require('../dist/identity/security');
    await db.query(`UPDATE "EvidenceAccessGrant" SET "expiresAt"=(now() at time zone 'UTC')-interval '1 minute'
      WHERE hash=$1`,[digest(expiration.code)]);
    await request('POST',base + '/download',404,{ code:expiration.code },officerToken);
    const temporary = await request('POST','/auth/login',200,{ email:'recipient@example.test', password:initialPassword });
    const revokedGrant = await request('POST',base + '/access',200,{},temporary.accessToken);
    await request('POST','/auth/logout',204,{ refreshToken:temporary.refreshToken });
    await request('POST',base + '/download',401,{ code:revokedGrant.code },temporary.accessToken);
    const grant = await request('POST',base + '/access',200,{},officerToken);
    await request('POST',base + '/download',404,{ code:grant.code },recipient.token);
    await request('POST',base + '/download',401,{ code:grant.code });
    const redeem = () => fetch(`http://127.0.0.1:${port+10}/api/v1${base}/download`,{
      method:'POST',headers:{ 'content-type':'application/json',authorization:'Bearer ' + officerToken },
      body:JSON.stringify({ code:grant.code }),signal:AbortSignal.timeout(10_000),
    });
    const outcomes = await Promise.all([redeem(),redeem()]);
    assert.deepEqual(outcomes.map(response => response.status).sort(),[200,404]);
    const downloaded = outcomes.find(response => response.status === 200);
    assert.match(downloaded.headers.get('content-disposition'),/^attachment/);
    assert.equal(downloaded.headers.get('cache-control'),'no-store');
    assert.equal(await downloaded.text(),pdf);
    await request('POST',base + '/download',404,{ code:grant.code },officerToken);
    await request('POST',base + '/verify',200,{ reference:'fixture-reviewed' },officerToken);
    await request('POST','/company-claims/' + claimId + '/decision',200,{
      action:'approve', reason:'authorityConfirmed',
    },reviewerToken);
    assert.equal((await request('GET','/company-claims/' + claimId + '/representation',200,undefined,recipient.token)).verifiedRepresentative,true);
    await request('POST',base + '/retention/hold',200,{},officerToken);
    await db.query(`UPDATE "EvidenceDocument" SET "retainUntil"=(now() at time zone 'UTC')-interval '1 minute' WHERE id=$1`,[uploaded.id]);
    await request('POST',base + '/retention/purge',409,{},officerToken);
    await request('POST',base + '/retention/release',200,{},officerToken);
    assert.equal((await request('POST',base + '/retention/purge',200,{},officerToken)).status,'purged');
    await request('POST',base + '/access',409,{},recipient.token);
    await request('GET','/company-claims/' + claimId + '/representation',409,undefined,recipient.token);
    await assert.rejects(db.query('DELETE FROM "EvidenceDocumentEvent"'));
    const reportId = randomUUID();
    const snapshot = { title:'Private retention fixture' };
    const snapshotHash = createHash('sha256').update(JSON.stringify(snapshot)).digest('hex');
    await db.query(`INSERT INTO "CommunityReport" (id,"reporterId","subjectId","targetId","targetType",reason,state,snapshot,"snapshotHash","snapshotRetainUntil")
      VALUES($1,$2,$3,$4,'post','other','overturned',$5,$6,(now() at time zone 'UTC')-interval '1 minute')`,
      [reportId,recipient.id,owner.id,randomUUID(),snapshot,snapshotHash]);
    const retention = '/community/review/' + reportId + '/retention';
    await request('GET','/community/review/retention',403,undefined,recipient.token);
    assert.equal((await request('GET','/community/review/retention',200,undefined,reviewerToken)).data[0].id,reportId);
    await request('POST',retention + '/hold',200,{},reviewerToken);
    await request('POST',retention + '/purge',409,{},reviewerToken);
    await request('POST',retention + '/release',200,{},reviewerToken);
    await request('POST',retention + '/purge',200,{},reviewerToken);
    const retained = (await db.query('SELECT snapshot,"snapshotHash" FROM "CommunityReport" WHERE id=$1',[reportId])).rows[0];
    assert.deepEqual(retained,{ snapshot:{},snapshotHash });
  });
});

test('B6 claim authorization, independent review and immutable history', async t => {
  const connection = new URL(process.env.DATABASE_URL);
  const isolated = 'index_claim_test_' + randomUUID().replaceAll('-', '');
  const root = new Client({ connectionString: connection.href });
  await root.connect();
  try {
    await root.query(`CREATE DATABASE "${isolated}"`);
  } catch (error) {
    await root.end();
    throw error;
  }
  connection.pathname = '/' + isolated;
  const db = new Client({ connectionString: connection.href });
  let stop;
  t.after(async () => {
    try {
      if (stop) await stop();
      await db.end();
      await root.query(`DROP DATABASE "${isolated}"`);
    } finally { await root.end(); }
  });
  const migration = spawnSync(process.execPath, ['node_modules/prisma/build/index.js', 'migrate', 'deploy'], {
    env: { ...process.env, DATABASE_URL: connection.href }, stdio: 'ignore', timeout: 90_000,
  });
  assert.equal(migration.status, 0, 'Disposable claim database migration');
  await db.connect();
  const running = await startServer(port + 6, { DATABASE_URL: connection.href });
  stop = running.stop;
  const { request } = running;
  const { passwordHash } = require('../dist/identity/security');
  const hash = await passwordHash(initialPassword);
  const roles = ['owner', 'applicant', 'outsider', 'reviewer-a', 'reviewer-b', 'officer'];
  const users = Object.fromEntries(roles.map(role => [role, randomUUID()]));
  const organization = randomUUID();
  const company = randomUUID();
  const secondCompany = randomUUID();
  const evidence = randomUUID();
  const tokens = {};
  for (const role of roles) {
    const email = role + '@example.test';
    await db.query(
      'INSERT INTO "User"(id,email,name,"passwordHash","emailVerifiedAt","claimReviewer") VALUES($1,$2,$3,$4,now(),$5)',
      [users[role], email, role, hash, ['applicant','reviewer-a','reviewer-b'].includes(role)],
    );
    tokens[role] = (await request('POST', '/auth/login', 200, { email, password: initialPassword })).accessToken;
  }
  await db.query('INSERT INTO "Organization" (id,name) VALUES($1,$2)', [organization,'Disposable B6 fixture']);
  await db.query('INSERT INTO "Membership" ("organizationId","userId",role) VALUES($1,$2,\'owner\')', [organization, users.owner]);
  await db.query('INSERT INTO "Country" (code,"nameAr","nameEn",published) VALUES(\'XQ\',\'اختبار\',\'Test\',true)');
  for (const [key, name] of [[company,'Claim test company'], [secondCompany,'Other claim test company']]) {
    await db.query(`INSERT INTO "Company"
      (id,"organizationId","countryCode","nameAr","nameEn","normalizedName","activityAr","activityEn",source,
       "sourceReference","reviewStatus","reviewedAt","reviewedBy","publicReviewReference",published)
      VALUES($1,$2,'XQ','اختبار',$3::text,lower($3::text),'اختبار','Test','Fixture','Private','reviewed',
       '2025-01-01',$4,'Fixture reference',true)`, [key, organization, name, users['reviewer-b']]);
  }
  const prefix = '/company-claims';
  const submit = prefix + '/company/' + company;
  const approve = { action: 'approve', reason: 'authorityConfirmed' };
  const revoke = { action: 'revoke', reason: 'authorityWithdrawn' };
  await request('POST', submit, 401, {});
  await request('POST', submit, 400, { document: 'blocked' }, tokens.applicant);
  const claim = await request('POST', submit, 201, {}, tokens.applicant);
  const path = prefix + '/' + claim.id;
  await request('POST', submit, 409, {}, tokens.applicant);
  await request('POST', submit, 409, {}, tokens.outsider);
  assert.deepEqual(await request('GET', prefix, 200, undefined, tokens.outsider), { data: [] });
  await request('GET', path + '/representation', 404, undefined, tokens.outsider);
  await request('POST', path + '/decision', 403, approve, tokens.outsider);
  await request('POST', path + '/decision', 403, approve, tokens.applicant);
  await request('POST', path + '/decision', 409, approve, tokens['reviewer-a']);
  await request('POST', path + '/decision', 200, { action: 'requestEvidence', reason: 'insufficientEvidence' }, tokens['reviewer-a']);
  await request('POST', path + '/actions/resubmit', 200, {}, tokens.applicant);
  await db.query(`INSERT INTO "RepresentationEvidence"
    (id,"companyId","applicantId",domain,reference,"verifiedBy","verifiedAt","expiresAt")
    VALUES($1,$2,$3,'example.test','private-provenance-id',$4,now()-interval '1 day',now()+interval '7 days')`,
    [evidence, company, users.applicant, users.officer]);
  const locked = await startServer(port + 7, { DATABASE_URL: connection.href, NODE_ENV: 'production' });
  try {
    const unavailable = await locked.request('POST', path + '/decision', 503, approve, tokens['reviewer-a']);
    assert.equal(unavailable.errorCode, 'CLAIM_VERIFICATION_UNAVAILABLE');
  } finally { await locked.stop(); }
  const outcomes = await Promise.all([tokens['reviewer-a'], tokens['reviewer-b']].map(token => fetch(
    `http://127.0.0.1:${port + 6}/api/v1${path}/decision`,
    { method: 'POST', headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json' },
      body: JSON.stringify(approve), signal: AbortSignal.timeout(10000) },
  )));
  assert.deepEqual(outcomes.map(r => r.status).sort(), [200, 409]);
  const winner = outcomes[0].status === 200 ? 'reviewer-a' : 'reviewer-b';
  const other = winner === 'reviewer-a' ? 'reviewer-b' : 'reviewer-a';
  const status = await request('GET', path + '/representation', 200, undefined, tokens.applicant);
  assert.deepEqual(Object.keys(status).sort(), ['companyId','expiresAt','verifiedRepresentative']);
  assert.equal(status.verifiedRepresentative, true);
  const different = await request('POST', prefix + '/company/' + secondCompany, 201, {}, tokens.applicant);
  const differentPath = prefix + '/' + different.id;
  await request('POST', differentPath + '/decision', 409, approve, tokens['reviewer-a']);
  await request('POST', differentPath + '/decision', 200, { action: 'reject', reason: 'insufficientEvidence' }, tokens['reviewer-a']);
  await request('POST', differentPath + '/actions/appeal', 200, {}, tokens.applicant);
  await request('POST', differentPath + '/decision', 403, approve, tokens['reviewer-a']);
  await request('POST', path + '/actions/correction', 200, {}, tokens.applicant);
  const publicCompany = await request('GET', '/directory/companies/' + company, 200);
  assert.equal(publicCompany.reviewStatus, 'reviewed');
  assert.equal(publicCompany.verifiedRepresentative, undefined);
  assert.equal(publicCompany.license, undefined);
  await request('GET', '/organizations/' + organization + '/directory/companies/' + company, 404, undefined, tokens.applicant);
  await request('POST', submit + '/dispute', 404, {}, tokens.outsider);
  await request('POST', submit + '/dispute', 200, {}, tokens.owner);
  await request('POST', path + '/actions/correction', 403, {}, tokens.applicant);
  await request('POST', path + '/decision', 403, revoke, tokens[winner]);
  await request('POST', path + '/decision', 200, revoke, tokens[other]);
  await request('GET', path + '/representation', 403, undefined, tokens.applicant);
  await request('POST', path + '/actions/appeal', 200, {}, tokens.applicant);
  await request('POST', path + '/decision', 403, approve, tokens[other]);
  await request('POST', path + '/decision', 200, approve, tokens[winner]);
  await db.query('UPDATE "RepresentationEvidence" SET "revokedAt"=now() WHERE id=$1', [evidence]);
  await request('POST', path + '/actions/correction', 409, {}, tokens.applicant);
  const events = await db.query('SELECT action FROM "ClaimEvent" WHERE "claimId"=$1 ORDER BY id', [claim.id]);
  assert.deepEqual(events.rows.map(row => row.action), ['submitted','requestEvidence','resubmit','approve','correctionRequested','disputed','revoke','appeal','approve']);
  await assert.rejects(db.query('UPDATE "ClaimEvent" SET action=\'altered\' WHERE "claimId"=$1', [claim.id]), /append-only/);
  const history = await request('GET', prefix, 200, undefined, tokens.applicant);
  assert.ok(!JSON.stringify(history).includes('private-provenance-id'));
  assert.ok(!JSON.stringify(history).includes(users.officer));
});

async function startServer(port, env = {}) {
  const base = `http://127.0.0.1:${port}/api/v1`;
  const occupied = await fetch(base + '/health/live', { signal: AbortSignal.timeout(1000) }).catch(() => null);
  assert.equal(occupied, null, `Test port ${port} is already serving HTTP`);
  let startupOutput = '';
  const proc = spawn(process.execPath, ['dist/main.js'], {
    env: { ...process.env, NODE_ENV: 'test', PORT: String(port), ...env },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  for (const stream of [proc.stdout, proc.stderr]) {
    stream.on('data', chunk => { startupOutput = (startupOutput + chunk).slice(-3500); });
  }
  const exited = once(proc, 'exit');
  const stop = async () => {
    if (proc.exitCode === null && proc.signalCode === null) proc.kill();
    await exited;
  };
  const request = async (method, path, status, body, token) => {
    const response = await fetch(base + path, {
      method,
      signal: AbortSignal.timeout(10_000),
      headers: {
        ...(body ? { 'content-type': 'application/json' } : {}),
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    assert.equal(response.status, status, `${method} ${path}`);
    return response.status === 204 ? null : response.json();
  };
  try {
    for (let attempt = 0; attempt < 150; attempt++) {
      if (proc.exitCode !== null) break;
      try {
        const response = await fetch(base + '/health/ready', { signal: AbortSignal.timeout(1000) });
        if (response.ok) return { request, stop };
      } catch {
        // The listener may still be starting.
      }
      await wait(100);
    }
    throw new Error(`Test API did not become ready\n${startupOutput}`);
  } catch (error) {
    await stop();
    throw error;
  }
}

async function mailboxCode(email, subject) {
  for (let attempt = 0; attempt < 20; attempt++) {
    const results = await (await fetch(`${mail}/search?query=${encodeURIComponent(`to:${email}`)}`)).json();
    const match = results.messages?.find(message => message.Subject === subject);
    if (match) {
      const message = await (await fetch(`${mail}/message/${match.ID}`)).json();
      const code = /: ([A-Za-z0-9_-]{43})/.exec(message.Text)?.[1];
      if (!code) throw new Error('Mailpit message did not have a usable code');
      return code;
    }
    await wait(100);
  }
  throw new Error('Mailpit did not receive the expected message');
}

test('real auth flows, session enforcement and organization isolation', async t => {
  const db = new Client({ connectionString: process.env.DATABASE_URL });
  await db.connect();
  t.after(async () => {
    try {
      await db.query('DELETE FROM "Organization" WHERE name = $1', [runId]);
      await db.query('DELETE FROM "User" WHERE email = ANY($1::text[])', [[...users, `failure-${runId}@example.test`]]);
    } finally {
      await db.end();
    }
  });
  const { request, stop } = await startServer(port);
  t.after(stop);
  const post = (path, status, body) => request('POST', '/auth/' + path, status, body);
  const login = (email, password = initialPassword, status = 200) =>
    post('login', status, { email, password });

  await request('GET', '/catalog/categories', 200);
  await request('GET', '/me', 401);
  await post('register', 400, { name: 'Invalid', email: users[0], password: 'short', role: 'owner' });

  const sessions = [];
  for (const email of users) {
    await post('register', 202, { name: 'B2 test', email, password: initialPassword });
    assert.equal((await login(email, initialPassword, 403)).errorCode, 'EMAIL_UNVERIFIED');
    const code = await mailboxCode(email, 'Verify your Index Logistics email');
    if (email === users[0]) {
      await post('verify-email', 400, { code, password: replacementPassword });
    }
    await post('verify-email', 204, { code, password: initialPassword });
    if (email === users[0]) await post('verify-email', 400, { code, password: initialPassword });
    sessions.push(await login(email));
  }
  const [owner, member, outsider] = sessions;
  const stored = await db.query('SELECT "passwordHash" FROM "User" WHERE email = $1', [users[0]]);
  assert.ok(stored.rows[0].passwordHash.startsWith('$argon2id$'));
  const accessHash = createHash('sha256').update(owner.accessToken).digest('hex');
  const hashed = await db.query('SELECT EXISTS(SELECT 1 FROM "Session" WHERE "accessHash"=$1) AS found', [accessHash]);
  assert.equal(hashed.rows[0].found, true);
  const profile = await request('PATCH', '/me', 200, { name: 'Updated', accountType: 'importer' }, owner.accessToken);
  assert.equal(profile.accountType, 'importer');
  assert.equal(profile.passwordHash, undefined);

  const organization = await request('POST', '/organizations', 201, { name: runId }, owner.accessToken);
  const org = `/organizations/${organization.id}`;
  await request('GET', org, 404, undefined, outsider.accessToken);
  await request('POST', org + '/members', 404, { email: users[1], role: 'member' }, outsider.accessToken);
  const added = await request('POST', org + '/members', 201, { email: users[1], role: 'member' }, owner.accessToken);
  assert.equal((await request('GET', org, 200, undefined, member.accessToken)).role, 'member');
  await request('POST', org + '/members', 403, { email: users[2], role: 'member' }, member.accessToken);
  await request('DELETE', org + '/members/' + profile.id, 403, undefined, owner.accessToken);
  await request('DELETE', org + '/members/' + added.userId, 204, undefined, owner.accessToken);
  await request('GET', org, 404, undefined, member.accessToken);

  await db.query('UPDATE "Session" SET "accessExpiresAt" = $2 WHERE "accessHash" = $1', [accessHash, new Date(0)]);
  await request('GET', '/me', 401, undefined, owner.accessToken);
  const rotated = await post('refresh', 200, { refreshToken: owner.refreshToken });
  await request('GET', '/me', 200, undefined, rotated.accessToken);
  await post('refresh', 401, { refreshToken: owner.refreshToken });
  await request('GET', '/me', 401, undefined, rotated.accessToken);
  await post('refresh', 401, { refreshToken: rotated.refreshToken });

  const beforeReset = await login(users[0]);
  await post('forgot-password', 202, { email: users[0] });
  const reset = await mailboxCode(users[0], 'Index Logistics password reset');
  await post('reset-password', 204, { code: reset, password: replacementPassword });
  await request('GET', '/me', 401, undefined, beforeReset.accessToken);
  await post('refresh', 401, { refreshToken: beforeReset.refreshToken });
  const current = await login(users[0], replacementPassword);
  await post('logout', 204, { refreshToken: current.refreshToken });
  await request('GET', '/me', 401, undefined, current.accessToken);

  for (let attempt = 0; attempt < 8; attempt++) {
    const result = await fetch(`http://127.0.0.1:${port}/api/v1/auth/forgot-password`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email: `unknown-${runId}@example.test` }),
    });
    if (attempt === 7) assert.equal(result.status, 429);
  }

  const offline = await startServer(port + 1, { MAILPIT_PORT: '1' });
  t.after(offline.stop);
  const failed = await offline.request('POST', '/auth/register', 202, {
    email: `failure-${runId}@example.test`, password: initialPassword, name: 'Mailbox failure test',
  });
  assert.deepEqual(failed, { status:'requestAccepted' });
  const existingReset = await offline.request('POST','/auth/forgot-password',202,{ email:users[0] });
  const unknownReset = await offline.request('POST','/auth/forgot-password',202,{ email:`unknown-${runId}@example.test` });
  assert.deepEqual(existingReset,unknownReset);
  const challenges = await db.query(`SELECT count(*)::int AS count FROM "EmailChallenge" c
    JOIN "User" u ON u.id=c."userId" WHERE u.email=ANY($1::text[])`,[[users[0],`failure-${runId}@example.test`]]);
  assert.equal(challenges.rows[0].count,0);
});

test('B3 taxonomy, authorized writing and published directory', async t => {
  const db = new Client({ connectionString: process.env.DATABASE_URL });
  await db.connect();
  const date = '2025-01-01';
  const nonce = randomUUID();
  const emails = ['reviewer', 'owner', 'outsider', 'reader'].map(role => `b3-${role}-${nonce}@example.test`);
  const cleanup = { organizations: [], products: [], countries: [] };
  t.after(async () => {
    try {
      await db.query('DELETE FROM "Organization" WHERE id = ANY($1::uuid[])', [cleanup.organizations]);
      await db.query('DELETE FROM "Product" WHERE id = ANY($1::uuid[])', [cleanup.products]);
      await db.query('DELETE FROM "HsCode" WHERE "sourceReference" = $1', [nonce]);
      await db.query('DELETE FROM "Country" WHERE code = ANY($1::text[])', [cleanup.countries]);
      await db.query('DELETE FROM "User" WHERE email = ANY($1::text[])', [emails]);
    } finally { await db.end(); }
  });

  const { request, stop } = await startServer(port + 2);
  t.after(stop);
  const { passwordHash } = require('../dist/identity/security');
  const hash = await passwordHash(initialPassword);
  await db.query(
    'INSERT INTO "User" (id, email, "passwordHash", name, "emailVerifiedAt", "directoryReviewer") SELECT id, email, $3, $4, now(), email = $5 FROM unnest($1::uuid[], $2::text[]) AS seeds(id, email)',
    [emails.map(() => randomUUID()), emails, hash, 'B3 integration fixture', emails[0]],
  );
  const tokens = [];
  for (const email of emails) {
    tokens.push((await request('POST', '/auth/login', 200, { email, password: initialPassword })).accessToken);
  }
  const [reviewer, owner, outsider, reader] = tokens;

  const ids = (prefix, amount) => Array.from({ length: amount }, (_, index) => prefix + '-' + String(index + 1).padStart(2, '0'));
  const firstTaxonomy = await request('GET', '/catalog/categories?include=metadata&limit=20', 200);
  const remainder = await request('GET', '/catalog/categories?include=metadata&after=' + firstTaxonomy.nextCursor, 200);
  assert.deepEqual([...firstTaxonomy.data, ...remainder.data].map(item => item.id), ids('CAT', 35));
  assert.equal(firstTaxonomy.data[0].nameAr, 'المستوردون');
  const sectors = await request('GET', '/catalog/sectors', 200);
  assert.deepEqual(sectors.data.map(item => item.id), ids('SEC', 8));
  assert.equal(sectors.data[7].nameAr, 'الأثاث والصناعات الخشبية');
  const indexedCategory = await request('GET', '/search?type=category&q=CAT-03', 200);
  assert.equal(indexedCategory.data[0].id, 'CAT-03');
  await request('GET', '/search?type=unsupported', 400);
  await request('GET', '/directory/companies?limit=51', 400);
  await request('POST', '/directory/reference/countries/XA', 401, { nameAr: 'اختبار', nameEn: 'Test', published: true });
  await request('POST', '/directory/reference/countries/XA', 403, { nameAr: 'اختبار', nameEn: 'Test', published: true }, owner);

  const countryFields = { nameAr: 'اختبار', nameEn: 'Test ' + nonce, published: true };
  for (const code of ['XA', 'XB']) {
    await request('POST', '/directory/reference/countries/' + code, 201, { ...countryFields, published: code === 'XA' }, reviewer);
    cleanup.countries.push(code);
  }
  const filterCountries = await request('GET', '/directory/countries?after=WZ', 200);
  assert.ok(filterCountries.data.some(item => item.code === 'XA'));
  assert.ok(filterCountries.data.every(item => item.code !== 'XB'));
  const productFields = {
    slug: 'test-' + nonce, nameAr: 'منتج اختبار', nameEn: 'Test product ' + nonce,
    aliases: ['B3 alias'], source: 'Test source', sourceReference: nonce, reviewedAt: date,
    published: true, sectorIds: ['SEC-01', 'SEC-02'],
  };
  const product = await request('POST', '/directory/reference/products', 201, productFields, reviewer);
  cleanup.products.push(product.id);
  const hsFields = {
    system: 'TEST', edition: '1', countryCode: 'XA', code: '010203',
    nameAr: 'رمز اختبار', nameEn: 'Test code', effectiveFrom: date, effectiveUntil: null,
    source: 'Test source', sourceReference: nonce, published: true,
  };
  const hs = await request('POST', '/directory/reference/hs-codes', 201, hsFields, reviewer);
  await request('POST', '/directory/reference/hs-codes', 409, hsFields, reviewer);
  await t.test('reference templates preview and import only validated drafts', async () => {
    const { readFileSync } = require('node:fs');
    const { unzipSync, zipSync, strFromU8, strToU8 } = require('fflate');
    const template = name => readFileSync('templates/reference-import/' + name);
    const send = async (kind, mode, name, contents, token, status = 200) => {
      const form = new FormData();
      form.append('file', new Blob([contents]), name);
      const response = await fetch(`http://127.0.0.1:${port + 2}/api/v1/directory/reference/imports/${kind}/${mode}`, {
        method: 'POST', body: form, headers: token ? { authorization: 'Bearer ' + token } : {},
        signal: AbortSignal.timeout(10000),
      });
      const result = await response.json();
      assert.equal(response.status, status, JSON.stringify(result));
      return result;
    };
    const slug = 'draft-' + nonce;
    const productRow = `${slug},منتج اختبار,Test draft,اسم بديل|Alias,SEC-01|SEC-02,Test source,${nonce}\r\n`;
    const csv = template('products.csv').toString('utf8') + productRow;
    await send('products', 'preview', 'products.csv', csv, undefined, 401);
    await send('products', 'apply', 'products.csv', csv, owner, 403);
    assert.equal((await send('products', 'apply', 'products.csv', csv + productRow, reviewer)).errors[0].code, 'DUPLICATE_PRODUCT');
    assert.equal((await send('products', 'preview', 'products.csv', csv, reviewer)).valid, 1);
    assert.equal((await db.query('SELECT id FROM "Product" WHERE slug=$1', [slug])).rowCount, 0);
    assert.equal((await send('products', 'apply', 'products.csv', csv, reviewer)).imported, 1);
    const { rows: [draft] } = await db.query('SELECT id,published,"reviewedAt",aliases FROM "Product" WHERE slug=$1', [slug]);
    cleanup.products.push(draft.id);
    assert.deepEqual(draft, { id: draft.id, published: false, reviewedAt: null, aliases: ['اسم بديل', 'alias'] });
    assert.equal((await db.query('SELECT count(*)::int AS n FROM "_ProductToSector" WHERE "A"=$1', [draft.id])).rows[0].n, 2);
    assert.equal((await send('products', 'apply', 'products.csv', csv, reviewer)).errors[0].code, 'DUPLICATE_PRODUCT');
    await request('GET', '/directory/products/' + draft.id, 404);

    const sheet = 'xl/worksheets/sheet1.xml';
    const hsCells = ['TEST', nonce, 'XA', '000012', date, '', 'رمز اختبار', 'Test draft code', 'Test source', nonce];
    const workbook = asNumber => {
      const files = unzipSync(template('hs-codes.xlsx'));
      const cells = hsCells.map((value, index) => {
        const address = String.fromCharCode(65 + index) + '2';
        return asNumber && index === 3 ? `<c r="${address}"><v>12</v></c>`
          : `<c r="${address}" t="inlineStr"><is><t>${value}</t></is></c>`;
      }).join('');
      files[sheet] = strToU8(strFromU8(files[sheet]).replace('</sheetData>', `<row r="2">${cells}</row></sheetData>`));
      return zipSync(files);
    };
    assert.equal((await send('hs-codes', 'preview', 'hs-codes.xlsx', workbook(true), reviewer, 400)).errorCode, 'IMPORT_TEXT_CELL_REQUIRED');
    assert.equal((await send('hs-codes', 'apply', 'hs-codes.xlsx', workbook(false), reviewer)).imported, 1);
    const { rows: [draftCode] } = await db.query('SELECT id,code,published FROM "HsCode" WHERE edition=$1', [nonce.toUpperCase()]);
    assert.deepEqual(draftCode, { id: draftCode.id, code: '000012', published: false });
    const map = template('classifications.csv').toString('utf8') + `${slug},test,${nonce},XA,000012,${date},${nonce}\r\n`;
    assert.equal((await send('classifications', 'apply', 'classifications.csv', map, reviewer)).imported, 1);
    const linked = await db.query('SELECT confirmed,"reviewedAt" FROM "ProductHsClassification" WHERE "productId"=$1 AND "hsCodeId"=$2', [draft.id, draftCode.id]);
    assert.deepEqual(linked.rows, [{ confirmed: false, reviewedAt: null }]);
    assert.equal((await send('classifications', 'preview', 'classifications.csv', map, reviewer)).errors[0].code, 'DUPLICATE_CLASSIFICATION');
  });
  const classification = { sourceReference: nonce, reviewedAt: date, confirmed: false };
  const crosswalk = `/directory/reference/products/${product.id}/hs-codes/${hs.id}`;
  await request('PUT', crosswalk, 200, classification, reviewer);
  assert.equal((await request('GET', '/directory/products/' + product.id, 200)).hsClassifications.length, 0);
  await request('PUT', crosswalk, 200, { ...classification, confirmed: true }, reviewer);
  assert.ok((await request('GET', '/directory/products?q=010203&sector=SEC-02', 200)).data.some(item => item.id === product.id));

  const org = await request('POST', '/organizations', 201, { name: nonce }, owner);
  const other = await request('POST', '/organizations', 201, { name: nonce }, outsider);
  cleanup.organizations.push(org.id, other.id);
  await request('POST', `/organizations/${org.id}/members`, 201, { email: emails[3], role: 'member' }, owner);
  const management = `/organizations/${org.id}/directory/companies`;
  const companyInput = {
    countryCode: 'XA', nameAr: 'شركة اختبار', nameEn: 'Test company ' + nonce,
    registrationId: nonce, activityAr: 'نشاط اختبار', activityEn: 'Test activity',
    source: 'Test provenance', sourceReference: 'PRIVATE-' + nonce,
    sectorIds: ['SEC-01', 'SEC-02'], categoryIds: ['CAT-01', 'CAT-02'], productIds: [product.id],
  };
  await request('POST', management, 403, companyInput, reader);
  await request('POST', management, 400, { ...companyInput, published: true }, owner);
  const company = await request('POST', management, 201, companyInput, owner);
  await request('POST', management, 409, { ...companyInput, nameEn: companyInput.nameEn.toUpperCase(), registrationId: null }, owner);
  await request('POST', management, 409, { ...companyInput, nameEn: companyInput.nameEn + ' different' }, owner);
  await request('GET', management + '/' + company.id, 200, undefined, reader);
  await request('GET', management + '/' + company.id, 404, undefined, outsider);
  const spoofedTenant = `/organizations/${other.id}/directory/companies/${company.id}`;
  await request('PUT', spoofedTenant, 404, companyInput, outsider);
  const publicPath = '/directory/companies/' + company.id;
  await request('GET', publicPath, 404);
  const companyPath = management + '/' + company.id;
  const branchInput = {
    countryCode: 'XA', branchKey: 'test-branch', nameEn: 'Test branch', nameAr: 'فرع اختبار',
    cityEn: 'Test city', cityAr: 'مدينة اختبار', sourceReference: 'BRANCH-PRIVATE-' + nonce,
  };
  const branch = await request('POST', companyPath + '/branches', 201, branchInput, owner);
  await request('POST', companyPath + '/branches', 409, branchInput, owner);
  const reviewPath = '/directory/review/companies/' + company.id;
  const review = { published: true, reviewStatus: 'verified', publicReviewReference: 'Approved public note', revision: company.revision };
  await request('PUT', reviewPath, 403, review, owner);
  await request('PUT', reviewPath, 409, review, reviewer);
  review.revision = (await request('GET', reviewPath, 200, undefined, reviewer)).revision;
  await request('PUT', reviewPath, 200, review, reviewer);
  const published = await request('GET', publicPath, 200);
  assert.equal(published.reviewStatus, 'verified');
  assert.equal(published.organizationId, undefined);
  assert.equal(published.registrationId, undefined);
  assert.equal(published.sourceReference, undefined);
  assert.equal(published.branches[0].sourceReference, undefined);
  await db.query('UPDATE "Company" SET "suspendedAt" = now() WHERE id=$1', [company.id]);
  await request('GET', publicPath, 404);
  const hidden = await request('GET', '/search?type=company&country=XA&sector=SEC-02&verification=verified&q=' + nonce, 200);
  assert.deepEqual(hidden, { data: [], nextCursor: null });
  const hiddenDirectory = await request('GET', '/directory/companies?country=XA&q=' + nonce, 200);
  assert.deepEqual(hiddenDirectory, { data: [], nextCursor: null });
  await db.query('UPDATE "Company" SET "suspendedAt" = NULL WHERE id=$1', [company.id]);

  const evidence = await request('POST', companyPath + '/trade-evidence', 201, {
    productId: product.id, originCode: 'XA', destinationCode: 'XB', observedOn: date,
    source: 'Private test source', sourceReference: nonce,
  }, owner);
  assert.equal((await request('GET', companyPath + '/trade-evidence', 200, undefined, owner)).data[0].id, evidence.id);
  await request('GET', companyPath + '/trade-evidence', 404, undefined, outsider);
  assert.equal((await request('GET', publicPath, 200)).tradeEvidence, undefined);
  const second = await request('POST', management, 201, {
    ...companyInput, nameEn: companyInput.nameEn + ' second', registrationId: null,
  }, owner);
  await request('PUT', '/directory/review/companies/' + second.id, 200, { ...review, revision: second.revision }, reviewer);
  const query = '/directory/companies?limit=1&sector=SEC-02&category=CAT-01&country=XA&q=' + nonce;
  const first = await request('GET', query, 200);
  const next = await request('GET', query + '&after=' + first.nextCursor, 200);
  assert.deepEqual(new Set([first.data[0].id, next.data[0].id]), new Set([company.id, second.id]));
  assert.equal(next.nextCursor, null);
  const list = '/directory/companies?country=XA&sector=SEC-02&category=CAT-02';
  const search = list + '&q=' + nonce;
  const byHs = list + '&activity=Test%20activity&limit=1&q=';
  const exactHs = byHs + encodeURIComponent('٠١.٠٢.٠٣');
  await db.query(`INSERT INTO "CommercialProfile" ("organizationId", role, "approvedAt")
    VALUES ($1, 'supplier', now())`, [org.id]);
  try {
    await request('GET', publicPath, 200);
    for (const path of [list, search]) {
      assert.ok((await request('GET', path, 200)).data.some(row => row.id === company.id));
    }
    const firstHs = await request('GET', exactHs, 200);
    assert.ok(firstHs.nextCursor);
    const nextHs = await request('GET', exactHs + '&after=' + firstHs.nextCursor, 200);
    assert.deepEqual(new Set([firstHs.data[0].id, nextHs.data[0].id]), new Set([company.id, second.id]));
    assert.equal(nextHs.nextCursor, null);
    assert.equal(firstHs.data[0].products[0].source, productFields.source);
    assert.equal(firstHs.data[0].products[0].sourceReference, undefined);
    assert.deepEqual((await request('GET', byHs + '0102', 200)).data, []);
    assert.deepEqual((await request('GET', byHs.replace('Test%20activity', 'Other') + '010203', 200)).data, []);
    for (const [role, secondaryRole] of [['supplier', 'importer'], ['importer', null]]) {
      await db.query(`UPDATE "CommercialProfile" SET role=$2, "secondaryRole"=$3
        WHERE "organizationId"=$1`, [org.id, role, secondaryRole]);
      await request('GET', publicPath, 404);
      for (const path of [list, search, exactHs]) {
        assert.ok(!(await request('GET', path, 200)).data.some(row => row.id === company.id));
      }
    }
  } finally {
    await db.query('DELETE FROM "CommercialProfile" WHERE "organizationId"=$1', [org.id]);
  }
  await request('PUT', companyPath + '/branches/' + branch.id, 200, { ...branchInput, cityEn: 'Edited' }, owner);
  await request('GET', publicPath, 404);
  await request('DELETE', companyPath, 204, undefined, owner);
  await request('GET', companyPath, 404, undefined, owner);
});

function workbook(active = false) {
  const { zipSync, strToU8 } = require('fflate');
  const cells = (row, values) => values.map((value, index) =>
    `<c r="${String.fromCharCode(65 + index)}${row}" t="inlineStr"><is><t>${value}</t></is></c>`).join('');
  return zipSync(Object.fromEntries(Object.entries({
    '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Import" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': `<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1">${cells(1, ['nameAr', 'nameEn', 'country', 'activityAr', 'activityEn'])}</row><row r="2">${cells(2, ['اختبار مصنف', 'Workbook test row', 'XA', 'اختبار', 'Test'])}${active ? '<c r="F2"><f>1+1</f><v>2</v></c>' : ''}</row></sheetData></worksheet>`,
  }).map(([name, value]) => [name, strToU8(value)])));
}

test('B4 real CSV and XLSX import, reconciliation, independent approval and rollback', async t => {
  const db = new Client({ connectionString: process.env.DATABASE_URL });
  await db.connect();
  const nonce = randomUUID();
  const emails = ['reviewer', 'owner', 'outsider', 'member'].map(role => `b4-${role}-${nonce}@example.test`);
  let organization;
  let otherOrganization;
  let countryCreated = false;
  t.after(async () => {
    try {
      if (organization) await db.query('DELETE FROM "Organization" WHERE id=$1', [organization]);
      if (otherOrganization) await db.query('DELETE FROM "Organization" WHERE id=$1', [otherOrganization]);
      if (countryCreated) await db.query('DELETE FROM "Country" WHERE "code"=$1', ['XA']);
      await db.query('DELETE FROM "User" WHERE email = ANY($1::text[])', [emails]);
    } finally { await db.end(); }
  });
  const { request, stop } = await startServer(port + 4);
  t.after(stop);
  const { passwordHash } = require('../dist/identity/security');
  const hash = await passwordHash(initialPassword);
  await db.query(
    'INSERT INTO "User" (id,email,"passwordHash",name,"emailVerifiedAt","directoryReviewer") SELECT id,email,$3,$4,now(),email=$5 FROM unnest($1::uuid[],$2::text[]) AS seeds(id,email)',
    [emails.map(() => randomUUID()), emails, hash, 'B4 integration fixture', emails[0]],
  );
  const tokens = [];
  for (const email of emails) {
    tokens.push((await request('POST', '/auth/login', 200, { email, password: initialPassword })).accessToken);
  }
  const [reviewer, owner, outsider, member] = tokens;
  organization = (await request('POST', '/organizations', 201, { name: nonce }, owner)).id;
  await request('POST', `/organizations/${organization}/members`, 201, { email: emails[3], role: 'member' }, owner);
  await request('POST', '/directory/reference/countries/XA', 201, {
    nameAr: 'بلد إختبار', nameEn: 'Import test country', published: true,
  }, reviewer);
  countryCreated = true;

  const scope = `/organizations/${organization}/imports`;
  const header = 'nameAr,nameEn,country,activityAr,activityEn,registrationId,contactEmail,contactPhone,website\r\n';
  const line = `شركة اختبار,  Import   Test ${nonce},بلد اختبار,نشاط اختبار,Test activity,r-${nonce},TEST@EXAMPLE.TEST,+١ ٢٠٢ ٥٥٥ ٠١٤٥,example.test\r\n`;
  const choices = { nameAr: 0, nameEn: 1, country: 2, activityAr: 3, activityEn: 4,
    registrationId: 5, contactEmail: 6, contactPhone: 7, website: 8 };
  const basic = { nameAr: 0, nameEn: 1, country: 2, activityAr: 3, activityEn: 4 };
  const upload = async (contents, fileName, key, status, bearer, allow = true, destination = scope) => {
    const form = new FormData();
    for (const [name, value] of Object.entries({
      source: 'Integration test dataset', sourceReference: 'Private reference ' + nonce,
      license: 'Integration test permission', allowPublication: String(allow),
    })) form.append(name, value);
    form.append('file', new Blob([contents]), fileName);
    const response = await fetch(`http://127.0.0.1:${port + 4}/api/v1${destination}`, {
      method: 'POST', body: form, signal: AbortSignal.timeout(12000),
      headers: { 'Idempotency-Key': key, ...(bearer ? { Authorization: 'Bearer ' + bearer } : {}) },
    });
    assert.equal(response.status, status, fileName);
    return response.json();
  };
  assert.deepEqual((await request('GET', '/directory/import-access', 200, undefined, owner)).organizations.map(org => org.id), [organization]);
  assert.equal((await request('GET', '/directory/import-access', 200, undefined, reviewer)).reviewer, true);
  await upload(header + line, 'data.csv', randomUUID(), 401);
  await upload(header + line, 'data.csv', randomUUID(), 404, outsider);
  await upload(header + line, 'data.csv', randomUUID(), 403, member);
  await upload(header + line, 'data.txt', randomUUID(), 400, owner);
  await upload(header + line, 'data.xlsx', randomUUID(), 400, owner);
  await upload(workbook(true), 'formula.xlsx', randomUUID(), 400, owner);
  await upload('x'.repeat(1024 * 1024 + 1), 'large.csv', randomUUID(), 413, owner);

  const bad = await upload(header + line + line + line.replace('Test activity', 'Changed activity'), 'duplicates.csv', randomUUID(), 201, owner);
  await request('POST', `${scope}/${bad.id}/apply`, 409, undefined, owner);
  const rejected = await request('POST', `${scope}/${bad.id}/preview`, 200, choices, owner);
  assert.deepEqual(rejected.errors.map(issue => issue.code), ['DUPLICATE_ROW', 'CONFLICTING_ROW']);
  assert.equal((await request('POST', `${scope}/${bad.id}/apply`, 200, { previewToken: rejected.previewToken }, owner)).status, 'validated');
  assert.equal((await request('GET', `${scope}/${bad.id}/errors`, 200, undefined, owner)).errors.length, 2);
  await request('POST', `${scope}/${bad.id}/rollback`, 200, undefined, owner);
  assert.equal((await request('GET', `${scope}/${bad.id}`, 200, undefined, owner)).status, 'rolledBack');

  const key = randomUUID();
  const batch = await upload(header + line, 'data.csv', key, 201, owner);
  assert.equal((await upload(header + line, 'data.csv', key, 201, owner)).id, batch.id);
  await upload(header + line + line, 'data.csv', key, 409, owner);
  await request('GET', `${scope}/${batch.id}`, 404, undefined, outsider);
  await request('POST', `${scope}/${batch.id}/preview`, 400, { ...choices, contactPhone: 1 }, owner);
  const stale = await request('POST', `${scope}/${batch.id}/preview`, 200,
    { ...choices, nameAr: 1, nameEn: 0 }, owner);
  const preview = await request('POST', `${scope}/${batch.id}/preview`, 200, choices, owner);
  assert.equal(preview.validCount, 1);
  assert.equal(preview.preview[0].data.countryCode, 'XA');
  assert.equal(preview.preview[0].data.nameEn, 'Import Test ' + nonce);
  assert.equal(preview.preview[0].data.contactEmail, 'test@example.test');
  assert.equal(preview.preview[0].data.contactPhone, '+12025550145');
  assert.equal(preview.preview[0].data.website, 'https://example.test/');
  assert.equal((await request('POST', `${scope}/${batch.id}/apply`, 409,
    { previewToken: stale.previewToken }, owner)).errorCode, 'IMPORT_PREVIEW_CHANGED');
  const apply = () => request('POST', `${scope}/${batch.id}/apply`, 200, { previewToken: preview.previewToken }, owner);
  for (const applied of await Promise.all([apply(), apply()])) {
    assert.equal(applied.createdCount, 1);
    assert.equal(applied.status, 'applied');
    assert.equal(applied.rows, undefined);
  }
  const stored = await db.query('SELECT c.id,c."importRowNumber",b.rows,b."contentHash" FROM "Company" c JOIN "ImportBatch" b ON c."importBatchId"=b.id WHERE b.id=$1', [batch.id]);
  assert.equal(stored.rows.length, 1);
  assert.equal(stored.rows[0].importRowNumber, 2);
  assert.equal(stored.rows[0].rows, null);
  assert.equal(stored.rows[0].contentHash, createHash('sha256').update(header + line).digest('hex'));
  const company = stored.rows[0].id;
  const profile = '/directory/companies/' + company;
  const review = '/directory/import-review/' + batch.id;
  const rationale = { reference: 'Public integration review reference', publicSource: 'Public test source' };
  await request('GET', profile, 404);
  await request('POST', review + '/approve', 403, rationale, owner);
  await request('PUT', '/directory/review/companies/' + company, 409, {
    revision: 1, published: true, reviewStatus: 'reviewed', publicReviewReference: 'Attempted bypass',
  }, reviewer);
  await db.query('UPDATE "User" SET "directoryReviewer"=true WHERE email=$1', [emails[1]]);
  await request('POST', review + '/approve', 403, rationale, owner);
  const reviewDetails = await request('GET', review, 200, undefined, reviewer);
  assert.equal(reviewDetails.companies[0].contactEmail, undefined);
  assert.equal((await request('POST', review + '/approve', 200, rationale, reviewer)).status, 'approved');
  const published = await request('GET', profile, 200);
  assert.equal(published.reviewStatus, 'reviewed');
  assert.equal(published.source, rationale.publicSource);
  assert.equal(published.sourceReference, undefined);
  assert.equal(published.contactPhone, undefined);
  await request('POST', `${scope}/${batch.id}/rollback`, 403, undefined, owner);

  const duplicate = await upload(header + line, 'duplicate.csv', randomUUID(), 201, owner);
  assert.equal((await request('POST', `${scope}/${duplicate.id}/preview`, 200, choices, owner)).errors[0].code, 'EXISTING_DUPLICATE');
  await request('POST', `${scope}/${duplicate.id}/rollback`, 200, undefined, owner);
  otherOrganization = (await request('POST', '/organizations', 201, { name: nonce }, outsider)).id;
  const otherScope = `/organizations/${otherOrganization}/imports`;
  const otherBatch = await upload(header + line, 'duplicate.csv', randomUUID(), 201, outsider, true, otherScope);
  const otherPreview = await request('POST', `${otherScope}/${otherBatch.id}/preview`, 200, choices, outsider);
  assert.equal(otherPreview.errors[0].code, 'EXISTING_CONFLICT');
  assert.deepEqual(otherPreview.preview, []);
  const changed = await upload(header + line.replace('Test activity', 'Changed activity'), 'conflict.csv', randomUUID(), 201, owner);
  assert.equal((await request('POST', `${scope}/${changed.id}/preview`, 200, choices, owner)).errors[0].code, 'EXISTING_CONFLICT');
  await request('POST', `${scope}/${changed.id}/rollback`, 200, undefined, owner);
  await request('POST', review + '/rollback', 200, undefined, reviewer);
  await request('POST', review + '/rollback', 200, undefined, reviewer);
  await request('GET', profile, 404);

  const excel = await upload(workbook(), 'private.xlsx', randomUUID(), 201, owner, false);
  const excelPath = `${scope}/${excel.id}`;
  const excelPreview = await request('POST', excelPath + '/preview', 200, basic, owner);
  assert.equal(excelPreview.validCount, 1);
  assert.equal((await request('POST', excelPath + '/apply', 200, { previewToken: excelPreview.previewToken }, owner)).createdCount, 1);
  await request('POST', '/directory/import-review/' + excel.id + '/approve', 409, rationale, reviewer);
  assert.equal((await request('POST', excelPath + '/rollback', 200, undefined, owner)).status, 'rolledBack');
  const count = await db.query('SELECT count(*)::int AS total FROM "Company" WHERE "organizationId"=$1', [organization]);
  assert.equal(count.rows[0].total, 0);
});
