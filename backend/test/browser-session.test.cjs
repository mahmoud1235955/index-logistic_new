require('reflect-metadata');
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { HttpException, Module } = require('@nestjs/common');
const { NestFactory } = require('@nestjs/core');
const { IdentityModule } = require('../dist/identity/identity.module');

test('same-origin browser sessions rotate privately and fail closed', async () => {
  const controller = Reflect.getMetadata('controllers', IdentityModule)
    .find(item => item.name === 'AuthController');
  const [authType, rateType, staffType] = Reflect.getMetadata('design:paramtypes', controller);
  const valid = new Set();
  let sequence = 0;
  let access = 0;
  const issue = () => {
    const refreshToken = String(++sequence).padStart(43, 'a');
    valid.add(refreshToken);
    return { accessToken: String(++access).padStart(43, 'b'), refreshToken, expiresIn: 600 };
  };
  const auth = {
    login: async () => issue(),
    refresh: async code => {
      if (!valid.delete(code)) throw new HttpException({errorCode: 'INVALID_SESSION'}, 401);
      return issue();
    },
    logout: async code => { valid.delete(code); },
  };
  class Fixture {}
  Module({
    controllers: [controller],
    providers: [
      { provide: authType, useValue: auth },
      { provide: rateType, useValue: { check() {} } },
      { provide: staffType, useValue: {} },
    ],
  })(Fixture);
  const app = await NestFactory.create(Fixture, { logger: false });
  app.setGlobalPrefix('api/v1');
  await app.listen(0, '127.0.0.1');
  try {
    const root = (await app.getUrl()) + '/api/v1/auth/';
    const sameOrigin = {'X-Index-Browser-Session': '1', 'Sec-Fetch-Site': 'same-origin'};
    const post = (path, body, headers = {}) => fetch(root + path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...headers },
      body: JSON.stringify(body),
    });
    const cookie = response => response.headers.get('set-cookie').split(';', 1)[0];
    const credentials = { email: 'fixture@example.test', password: 'test-fixture' };

    const native = await post('login', credentials);
    assert.equal(native.status, 200);
    assert.equal(native.headers.has('set-cookie'), false);
    assert.match((await native.json()).refreshToken, /^[A-Za-z0-9_-]{43}$/);

    const login = await post('login', credentials, sameOrigin);
    assert.equal(login.status, 200);
    assert.equal((await login.json()).refreshToken, undefined);
    for (const attribute of ['HttpOnly', 'Secure', 'SameSite=Strict', 'Path=/api/v1/auth']) {
      assert.ok(login.headers.get('set-cookie').includes(attribute));
    }
    const issued = cookie(login);
    const foreign = await post('refresh', {}, { ...sameOrigin, 'Sec-Fetch-Site': 'cross-site', Cookie: issued });
    assert.equal(foreign.status, 403);
    const restored = await post('refresh', {}, { ...sameOrigin, Cookie: issued });
    assert.equal(restored.status, 200);
    assert.equal((await restored.json()).refreshToken, undefined);
    assert.notEqual(cookie(restored), issued);
    const rotated = cookie(restored);

    const logout = await post('logout', {}, { ...sameOrigin, Cookie: rotated });
    assert.equal(logout.status, 204);
    assert.match(logout.headers.get('set-cookie'), /Expires=Thu, 01 Jan 1970/);
    const revoked = await post('refresh', {}, { ...sameOrigin, Cookie: rotated });
    assert.equal(revoked.status, 401);
    assert.match(revoked.headers.get('set-cookie'), /Expires=Thu, 01 Jan 1970/);

    const expired = cookie(await post('login', credentials, sameOrigin));
    valid.clear(); // Exercise the controller's handling of an expired backing session.
    assert.equal((await post('refresh', {}, { ...sameOrigin, Cookie: expired })).status, 401);
    assert.equal((await post('refresh', {}, sameOrigin)).status, 401);
  } finally {
    await app.close();
  }
});
