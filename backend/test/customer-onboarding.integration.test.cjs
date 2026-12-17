const assert = require('node:assert/strict');
const { test } = require('node:test');
const { Module } = require('@nestjs/common');
const { NestFactory } = require('@nestjs/core');
const { Database } = require('../dist/database');
const { IdentityModule } = require('../dist/identity/identity.module');
const { passwordHash } = require('../dist/identity/security');

test('customer onboarding and organization management enforce identity and tenant roles over HTTP', async () => {
  const url = new URL(process.env.DATABASE_URL);
  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.pathname, '/index_onboarding_test');
  class TestApp {}
  Module({ imports: [IdentityModule] })(TestApp);
  const app = await NestFactory.create(TestApp, { logger: false });
  try {
    app.setGlobalPrefix('api/v1');
    await app.listen(0, '127.0.0.1');
    const db = app.get(Database);
    const password = 'Local-isolated-fixture-password-1';
    const hash = await passwordHash(password);
    const users = {};
    const tokens = {};
    async function request(method, route, status, body, actor) {
      const r = await fetch('http://127.0.0.1:' + app.getHttpServer().address().port + '/api/v1/' + route, {
        method, headers: { ...(body ? { 'content-type': 'application/json' } : {}),
          ...(actor ? { authorization: 'Bearer ' + tokens[actor] } : {}) }, body: body ? JSON.stringify(body) : undefined,
      });
      const result = r.status === 204 ? null : await r.json();
      assert.equal(r.status, status, JSON.stringify(result));
      return result;
    }
    for (const actor of ['owner','admin','member','outsider','pending']) {
      const email = actor + '@index-onboarding.example.test';
      users[actor] = await db.user.create({ data: { name: actor, email, passwordHash: hash,
        emailVerifiedAt: actor === 'pending' ? null : new Date() } });
      const login = await request('POST','auth/login',actor === 'pending' ? 403 : 200,{ email,password });
      tokens[actor] = login.accessToken;
    }
    await request('GET','me/profile-options',401);
    const options = await request('GET','me/profile-options',200,undefined,'owner');
    assert.ok(options.countries.some(country => country.code === 'EG'));
    assert.ok(options.sectors.some(sector => sector.id === 'SEC-01'));
    const profile = { name:'Customer',accountKind:'business',accountType:'importer',profileCountryCode:'EG',
      jobTitle:'Logistics manager',businessActivity:'Freight planning',businessSectorIds:['SEC-01'] };
    await request('PATCH','me',400,{...profile,directoryReviewer:true},'owner');
    await request('PATCH','me',400,{...profile,profileCountryCode:'ZZ'},'owner');
    await request('PATCH','me',200,profile,'owner');
    const saved = await request('GET','me',200,undefined,'owner');
    for (const [key,value] of Object.entries(profile)) assert.deepEqual(saved[key],value);
    const org = await request('POST','organizations',201,{name:'Customer project'},'owner');
    const list = await request('GET','organizations',200,undefined,'owner');
    assert.equal(list[0].role,'owner');
    assert.equal(list[0].organization.id,org.id);
    assert.deepEqual(await request('GET','organizations',200,undefined,'outsider'),[]);
    const route = 'organizations/'+org.id;
    await request('GET',route+'/members',404,undefined,'outsider');
    await request('POST',route+'/members',404,{email:users.pending.email,role:'member'},'owner');
    await request('POST',route+'/members',201,{email:users.admin.email,role:'admin'},'owner');
    await request('POST',route+'/members',403,{email:users.member.email,role:'admin'},'admin');
    await request('POST',route+'/members',201,{email:users.member.email,role:'member'},'admin');
    await request('POST',route+'/members',403,{email:users.outsider.email,role:'member'},'member');
    const members = await request('GET',route+'/members',200,undefined,'admin');
    assert.equal(members.length,3);
    assert.ok(members.every(row=>!('email' in row.user)));
    assert.deepEqual(members.filter(row=>row.manageable).map(row=>row.userId),[users.member.id]);
    await request('PATCH',route,404,{name:'Other name'},'admin');
    await request('PATCH',route,200,{name:'Renamed organization'},'owner');
    await request('DELETE',route+'/members/'+users.owner.id,403,undefined,'admin');
    await request('DELETE',route+'/members/'+users.member.id,204,undefined,'admin');
    await request('GET',route+'/members',404,undefined,'member');
    assert.equal(await db.companyClaim.count(),0);
    assert.equal(await db.commercialProfile.count(),0);
    assert.equal(await db.user.count({where:{directoryReviewer:true}}),0);
  } finally {
    await app.close();
  }
});
