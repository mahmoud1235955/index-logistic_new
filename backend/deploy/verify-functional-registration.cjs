const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { setTimeout: wait } = require('node:timers/promises');

const api = 'http://127.0.0.1:3000/api/v1/';
const mail = 'http://mail:8025/api/v1/';

async function request(route, expected, body, token) {
  const response = await fetch(api + route, {
    method: body ? 'POST' : 'GET',
    headers: {
      ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(5000),
  });
  assert.equal(response.status, expected, route);
  return response.status === 204 ? undefined : response.json();
}

async function mailbox(route) {
  const response = await fetch(mail + route, { signal: AbortSignal.timeout(5000) });
  assert.equal(response.status, 200, 'internal Mailpit API');
  return response.json();
}

async function verify() {
  assert.equal(process.env.INDEX_FUNCTIONAL_MAILPIT, '1', 'run inside the functional API container');
  const email = `registration-${randomUUID()}@functional.example.test`;
  const password = 'Test-' + randomBytes(18).toString('hex');
  await request('auth/register', 202, { email, password, name: 'Functional registration test' });
  await request('auth/login', 403, { email, password });
  let message;
  for (let attempt = 0; attempt < 10 && !message; attempt++) {
    const { messages } = await mailbox('messages');
    message = messages.find(row => row.To.some(recipient => recipient.Address === email));
    if (!message) await wait(200);
  }
  assert.ok(message, 'verification challenge captured in Mailpit');
  const detail = await mailbox('message/' + encodeURIComponent(message.ID));
  const code = detail.Text.match(/Paste this code into Index Logistics: ([A-Za-z0-9_-]{43})/)?.[1];
  assert.ok(code, 'verification code found');
  await request('auth/verify-email', 204, { code, password });
  await request('auth/verify-email', 400, { code, password });
  const { accessToken } = await request('auth/login', 200, { email, password });
  assert.ok(accessToken, 'verified user can sign in');
  for (const route of ['trade-explorer/admin/batches', 'billing/admin', 'community/disclosures/review',
    'community/review/reports', 'notifications/templates', 'leopard/admin/requests']) {
    await request(route, 403, undefined, accessToken);
  }
  console.log('Mailpit registration, one-time verification, sign-in and authenticated customer denials passed.');
}

verify().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
