const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const { randomUUID, createHash } = require('node:crypto');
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
  const failed = await offline.request('POST', '/auth/register', 503, {
    email: `failure-${runId}@example.test`, password: initialPassword, name: 'Mailbox failure test',
  });
  assert.equal(failed.errorCode, 'EMAIL_UNAVAILABLE');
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
  await request('GET', '/directory/companies?limit=51', 400);
  await request('POST', '/directory/reference/countries/XA', 401, { nameAr: 'اختبار', nameEn: 'Test', published: true });
  await request('POST', '/directory/reference/countries/XA', 403, { nameAr: 'اختبار', nameEn: 'Test', published: true }, owner);

  const countryFields = { nameAr: 'اختبار', nameEn: 'Test ' + nonce, published: true };
  for (const code of ['XA', 'XB']) {
    await request('POST', '/directory/reference/countries/' + code, 201, countryFields, reviewer);
    cleanup.countries.push(code);
  }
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
  await request('PUT', companyPath + '/branches/' + branch.id, 200, { ...branchInput, cityEn: 'Edited' }, owner);
  await request('GET', publicPath, 404);
  await request('DELETE', companyPath, 204, undefined, owner);
  await request('GET', companyPath, 404, undefined, owner);
});
