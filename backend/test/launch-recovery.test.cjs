const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const { setTimeout: pause } = require('node:timers/promises');
const { test } = require('node:test');
const { Client } = require('pg');

test('combined directory filters and readiness recovery on an isolated HTTP runtime', async t => {
  const connectionString = process.env.INDEX_OUTBOX_TEST_DATABASE_URL;
  if (!connectionString || new URL(connectionString).pathname !== '/index_launch_outbox') {
    throw Error('Use the migrated disposable index_launch_outbox database');
  }
  const root = 'http://127.0.0.1:18573/api/v1';
  const db = new Client({ connectionString });
  await db.connect();
  t.after(() => db.end());
  const api = spawn(process.execPath, ['dist/main.js'], {
    env: { ...process.env, DATABASE_URL: connectionString, PORT: '18573', NODE_ENV: 'production',
      M6_PRODUCTION_AUTH_EMAIL: '0' },
  });
  let logs = '';
  api.stdout.on('data', data => { logs += data; });
  api.stderr.on('data', data => { logs += data; });
  const exited = once(api,'exit');
  t.after(async()=>{ if(api.exitCode===null) api.kill(); await exited; });
  let ready;
  for(let i=0;i<80;i++) {
    if(api.exitCode!==null) throw Error('Isolated API did not start');
    try { ready=await fetch(root+'/health/ready'); if(ready.ok) break; } catch {}
    await pause(125);
  }
  assert.equal(ready?.status,200);

  const query = '/directory/companies?category=CAT-02&sector=SEC-01&product=12345678-1234-4234-8234-123456789012';
  const results = await Promise.all(Array.from({length:12},()=>fetch(root+query)));
  for(const response of results) {
    assert.equal(response.status,200);
    assert.deepEqual((await response.json()).data,[]);
  }

  await db.query('ALTER TABLE "AuthEmailJob" RENAME TO "AuthEmailJob_readiness_fixture"');
  try {
    const unhealthy=await fetch(root+'/health/ready');
    assert.equal(unhealthy.status,503);
    assert.equal((await unhealthy.json()).errorCode,'DATABASE_NOT_READY');
    assert.match(logs,/database_readiness_failed/);
    assert.ok(logs.includes(unhealthy.headers.get('x-request-id')));
    assert.equal((await fetch(root+'/health/live')).status,200);
  } finally {
    await db.query('ALTER TABLE "AuthEmailJob_readiness_fixture" RENAME TO "AuthEmailJob"');
  }
  const recovered=await fetch(root+'/health/ready');
  assert.equal(recovered.status,200);
  assert.match(logs,/database_readiness_recovered/);
  assert.ok(logs.includes(recovered.headers.get('x-request-id')));
});
