const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const { Database } = require('../dist/database');
const { StaffMfa } = require('../dist/identity/staff-mfa');
const { AuthEmailOutbox } = require('../dist/identity/auth-email-outbox');
const { AuthService } = require('../dist/identity/auth.service');
const { IdentityModule } = require('../dist/identity/identity.module');

const hasCode = code => error => error.getResponse?.().errorCode === code;

test('production outbox lifecycle, restart-safe retries, timing and concurrent leases', async t => {
  const databaseUrl = process.env.INDEX_OUTBOX_TEST_DATABASE_URL;
  if (!databaseUrl || new URL(databaseUrl).pathname !== '/index_launch_outbox') {
    throw Error('Use the migrated disposable index_launch_outbox database');
  }
  const db = new Database({ databaseUrl });
  const work = await fs.mkdtemp(path.join(os.tmpdir(), 'index-mail-fixture-'));
  const token = path.join(work,'token');
  const storageKey = path.join(work,'key');
  await fs.writeFile(token,'fixture-token-never-used-externally');
  await fs.writeFile(storageKey,Buffer.alloc(32,88).toString('base64'));
  const values = { NODE_ENV:'production', M6_PRODUCTION_AUTH_EMAIL:'0',
    M6_MAIL_ENDPOINT:'https://relay.example.test/auth', M6_MAIL_FROM:'auth@example.test',
    M6_MAIL_TOKEN_FILE:token, M6_KEY_FILE:storageKey };
  const previous = Object.fromEntries(Object.keys(values).map(key=>[key,process.env[key]]));
  Object.assign(process.env,values);
  t.after(async()=>{
    await db.$disconnect();
    for(const [key,value] of Object.entries(previous)) {
      if(value===undefined) delete process.env[key]; else process.env[key]=value;
    }
    await fs.rm(work,{recursive:true});
  });
  const worker = new AuthEmailOutbox(db);
  const auth = new AuthService(db,new StaffMfa(db),worker);
  const fixtureId = randomUUID();
  const known = fixtureId + '-known@example.test';
  const unknown = fixtureId + '-absent@example.test';
  const password = 'Fixture-password-only-1';
  const next = 'Fixture-password-only-2';
  const input = { email:known,name:'Local fixture',password };
  await assert.rejects(auth.register(input),hasCode('EMAIL_UNAVAILABLE'));
  assert.equal(await db.authEmailJob.count(),0);
  process.env.M6_PRODUCTION_AUTH_EMAIL='1';
  const deliveries=[];
  let failNext=false;
  let relayDelay=0;
  let onRelayStart;
  t.mock.method(globalThis,'fetch',async(url,options)=>{
    assert.equal(String(url),'https://relay.example.test/auth');
    assert.equal(options.redirect,'error');
    const delivery={id:options.headers['idempotency-key'],...JSON.parse(options.body)};
    deliveries.push(delivery);
    if(relayDelay) {
      onRelayStart?.();
      await new Promise(resolve=>setTimeout(resolve,relayDelay));
    }
    if(failNext){failNext=false;return new Response(null,{status:503});}
    return Response.json({messageId:'controlled-fixture'});
  });
  const code = () => deliveries.at(-1).text.split(' ').at(-1);
  assert.equal(await auth.register(input),undefined);
  assert.equal(await db.user.findUnique({where:{email:known}}),null);
  assert.equal(deliveries.length,0);
  const stored=await db.authEmailJob.findFirstOrThrow();
  assert.equal(Buffer.from(stored.payload).includes(Buffer.from(known)),false);
  assert.equal(Buffer.from(stored.payload).includes(Buffer.from(password)),false);
  await worker.tick();
  const verification=code();
  await db.emailChallenge.updateMany({data:{expiresAt:new Date(0)}});
  await assert.rejects(auth.verifyEmail(verification,password),hasCode('INVALID_CODE'));
  await auth.register(input);
  await worker.tick();
  const validVerification=code();
  await auth.verifyEmail(validVerification,password);
  await assert.rejects(auth.verifyEmail(validVerification,password),hasCode('INVALID_CODE'));

  assert.equal(await auth.requestReset(unknown),undefined);
  await worker.tick();
  assert.equal(deliveries.length,2);
  assert.equal(await auth.requestReset(known),undefined);
  failNext=true;
  await worker.tick();
  const first=deliveries.at(-1);
  await db.authEmailJob.updateMany({data:{availableAt:new Date(0)}});
  await new AuthEmailOutbox(db).tick();
  assert.deepEqual(deliveries.at(-1),first);
  const expiredReset=code();
  await db.emailChallenge.updateMany({data:{expiresAt:new Date(0)}});
  await assert.rejects(auth.reset(expiredReset,next),hasCode('INVALID_CODE'));

  await auth.requestReset(known);
  const count=deliveries.length;
  await Promise.all([worker.tick(),new AuthEmailOutbox(db).tick()]);
  assert.equal(deliveries.length,count+1);
  const reset=code();
  const old=await auth.login(known,password);
  await auth.reset(reset,next);
  await assert.rejects(auth.session('Bearer '+old.accessToken),hasCode('INVALID_SESSION'));
  await assert.rejects(auth.reset(reset,next),hasCode('INVALID_CODE'));
  await assert.rejects(auth.login(known,password),hasCode('INVALID_CREDENTIALS'));
  assert.ok((await auth.login(known,next)).accessToken);

  for(let i=0;i<10;i++) await auth.requestReset(i%2?unknown:known);
  await db.authEmailJob.deleteMany({});
  relayDelay=400;
  await auth.requestReset(known);
  const relayStarted=new Promise(resolve=>{ onRelayStart=resolve; });
  const deliveryInProgress=worker.tick();
  await relayStarted;
  const samples={known:[],unknown:[]};
  for(let i=0;i<40;i++) {
    const recipients=i%2?[known,unknown]:[unknown,known];
    for(const recipient of recipients) {
      const start=performance.now();
      await auth.requestReset(recipient);
      samples[recipient===known?'known':'unknown'].push(performance.now()-start);
    }
  }
  await deliveryInProgress;
  const stats=series=>{
    series.sort((a,b)=>a-b);
    const percentile = value => +series[Math.ceil(value*series.length)-1].toFixed(2);
    return {p50:percentile(0.5),p95:percentile(0.95)};
  };
  const summary={known:stats(samples.known),unknown:stats(samples.unknown),samplePerGroup:40,relayDelay};
  console.log('Outbox reset timing (ms)',JSON.stringify(summary));
  assert.ok(Math.abs(summary.known.p95-summary.unknown.p95)<100);
  assert.ok(summary.known.p95<200 && summary.unknown.p95<200);
  const registrations={known:[],unknown:[]};
  for(let i=0;i<20;i++) {
    for(const recipient of i%2?[known,unknown]:[unknown,known]) {
      const start=performance.now();
      await auth.register({...input,email:recipient});
      registrations[recipient===known?'known':'unknown'].push(performance.now()-start);
    }
  }
  const registrationTiming={known:stats(registrations.known),unknown:stats(registrations.unknown),samplePerGroup:20};
  console.log('Outbox registration timing (ms)',JSON.stringify(registrationTiming));
  assert.ok(Math.abs(registrationTiming.known.p95-registrationTiming.unknown.p95)<150);
  await db.authEmailJob.deleteMany({});
});

test('actual authentication rate limiter enforces per-IP limits and clears expired buckets', t => {
  const Limiter = Reflect.getMetadata('providers', IdentityModule).find(provider => provider.name === 'AuthRateLimit');
  const limiter = new Limiter();
  let now = 100000;
  t.mock.method(Date, 'now', () => now);
  for (let i=0; i<8; i++) limiter.check('192.0.2.1','email',8);
  assert.throws(() => limiter.check('192.0.2.1','email',8), hasCode('RATE_LIMITED'));
  assert.doesNotThrow(() => limiter.check('192.0.2.2','email',8));
  now += 60_000;
  assert.doesNotThrow(() => limiter.check('192.0.2.1','email',8));
});
