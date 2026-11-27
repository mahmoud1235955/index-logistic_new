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

  await db.query('UPDATE "Session" SET "accessExpiresAt" = now() WHERE "accessHash" = $1', [accessHash]);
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
