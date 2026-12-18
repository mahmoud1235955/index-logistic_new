const assert = require('node:assert/strict');
const { test } = require('node:test');
const { Module } = require('@nestjs/common');
const { NestFactory } = require('@nestjs/core');
const { Database } = require('../dist/database');
const { CommunityModule } = require('../dist/community/community.module');
const { passwordHash } = require('../dist/identity/security');

test('two authenticated accounts see opposite directions and can only perform authorized transitions', async () => {
  const url = new URL(process.env.DATABASE_URL);
  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.pathname, '/index_contact_test');
  class TestApp {}
  Module({ imports: [CommunityModule] })(TestApp);
  const app = await NestFactory.create(TestApp, { logger: false });
  const users = {};
  const tokens = {};
  try {
    await app.listen(0, '127.0.0.1');
    const base = 'http://127.0.0.1:' + app.getHttpServer().address().port + '/';
    const db = app.get(Database);
    const password = 'Disposable-contact-fixture-123';
    const hash = await passwordHash(password);
    const call = async (actor, method, route, status, body) => {
      const response = await fetch(base + route, {
        method,
        headers: {
          ...(actor ? { authorization: 'Bearer ' + tokens[actor] } : {}),
          ...(body ? { 'content-type': 'application/json' } : {}),
        },
        body: body && JSON.stringify(body),
      });
      const data = response.status === 204 ? null : await response.json();
      assert.equal(response.status, status, method + ' ' + route + ' ' + JSON.stringify(data));
      if (method === 'GET' && route === 'community/contacts' && status === 200) {
        assert.equal(response.headers.get('cache-control'), 'private, no-store');
      }
      return data;
    };
    for (const actor of ['sender', 'recipient', 'outsider']) {
      const email = actor + '@index-contact.example.test';
      users[actor] = await db.user.create({ data: {
        name: actor, email, passwordHash: hash, emailVerifiedAt: new Date(),
      } });
      tokens[actor] = (await call(null, 'POST', 'auth/login', 200, { email, password })).accessToken;
      assert.equal((await call(actor, 'GET', 'me', 200)).email, email);
    }
    assert.notEqual(tokens.sender, tokens.recipient);
    const consent = { version: 'm3-local-v1', posting: true, contact: true };
    await call('recipient', 'PUT', 'community/consent', 200, consent);
    const organization = await call('recipient', 'POST', 'organizations', 201, { name: 'Synthetic organization' });
    const post = await call('recipient', 'POST', 'community/posts', 201, {
      organizationId: organization.id, kind: 'question', title: 'Synthetic question', description: 'Disposable fixture',
    });
    const request = 'community/posts/' + post.id + '/contact';
    const list = actor => call(actor, 'GET', 'community/contacts', 200);
    await call('sender', 'POST', request, 403, {});
    await call('sender', 'PUT', 'community/consent', 200, consent);
    const first = await call('sender', 'POST', request, 201, {});
    const duplicate = await call('sender', 'POST', request, 201, {});
    assert.equal(first.id, duplicate.id);
    const contact = 'community/contacts/' + first.id;
    const messages = contact + '/messages';
    const get = async actor => (await list(actor)).data.find(row => row.id === first.id);
    const outgoing = await get('sender');
    const incoming = await get('recipient');
    assert.equal(outgoing.direction, 'outgoing');
    assert.equal(incoming.direction, 'incoming');
    assert.equal(outgoing.incoming, false);
    assert.equal(incoming.incoming, true);
    assert.equal(outgoing.name, 'recipient');
    assert.equal(incoming.name, 'sender');
    assert.equal(outgoing.createdAt, incoming.createdAt);
    assert.ok(Date.parse(incoming.createdAt));
    assert.ok(!JSON.stringify(incoming).includes('@'));
    assert.deepEqual((await list('outsider')).data, []);
    await call('outsider', 'POST', contact + '/response', 404, { accept: true, epoch: first.epoch ?? 1 });
    await call('sender', 'POST', contact + '/response', 403, { accept: true, epoch: outgoing.epoch });
    await call('recipient', 'POST', contact + '/cancel', 403, { epoch: outgoing.epoch });
    await call('recipient', 'POST', messages, 403, { text: 'Blocked before acceptance' });
    await call('sender', 'POST', contact + '/cancel', 200, { epoch: outgoing.epoch });
    assert.equal(await get('recipient'), undefined);
    assert.equal(await get('sender'), undefined);
    await call('sender', 'POST', messages, 403, { text: 'Blocked after cancellation' });
    assert.equal((await call('sender', 'POST', request, 201, {})).id, first.id);
    const reopened = await get('recipient');
    assert.ok(reopened.epoch > outgoing.epoch);
    await call('recipient', 'POST', contact + '/response', 409, { accept: true, epoch: outgoing.epoch });
    await call('recipient', 'POST', contact + '/response', 200, { accept: true, epoch: reopened.epoch });
    assert.equal((await get('sender')).state, 'accepted');
    assert.equal((await get('recipient')).state, 'accepted');
    await call('sender', 'POST', contact + '/cancel', 403, { epoch: reopened.epoch });
    await call('sender', 'POST', messages, 201, { text: 'Synthetic sender message' });
    await call('recipient', 'POST', messages, 201, { text: 'Synthetic recipient reply' });
    for (const [actor, ownsSender] of [['sender', true], ['recipient', false]]) {
      const inbox = (await call(actor, 'GET', messages, 200)).data;
      assert.equal(inbox.length, 2);
      assert.equal(inbox.find(row => row.text === 'Synthetic sender message').mine, ownsSender);
      assert.equal(inbox.find(row => row.text === 'Synthetic recipient reply').mine, !ownsSender);
    }
    await call('recipient', 'PUT', 'community/consent', 200, { ...consent, contact: false });
    await call('sender', 'GET', messages, 403);
    await call('recipient', 'PUT', 'community/consent', 200, consent);
    await call('sender', 'POST', request, 201, {});
    const finalEpoch = (await get('recipient')).epoch;
    await call('recipient', 'POST', contact + '/response', 200, { accept: false, epoch: finalEpoch });
    assert.equal((await get('sender')).state, 'declined');
    assert.equal((await get('recipient')).state, 'declined');
    await call('sender', 'POST', messages, 403, { text: 'Blocked after decline' });
    await db.commercialProfile.create({ data: {
      organizationId: organization.id, role: 'importer', approvedAt: new Date(),
    } });
    assert.equal((await get('sender')).name, undefined);
    assert.equal((await get('recipient')).name, 'sender');
    await call('recipient', 'POST', contact + '/block', 204, {});
    assert.equal(await get('sender'), undefined);
    await call('sender', 'GET', messages, 404);
    assert.equal(await db.memberContact.count({ where: { id: first.id } }), 1);
  } finally {
    await app.close();
  }
});
