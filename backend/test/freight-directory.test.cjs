const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { FreightService } = require('../dist/freight/freight.module');
const { publicCompanyEligibility } = require('../dist/directory/public-company');

const actor = randomUUID(), owner = randomUUID(), provider = randomUUID();
const request = randomUUID(), company = randomUUID();

function fixture({ eligible = true, leopardService } = {}) {
  const result = { id: request, revision: 2, status: 'submitted' };
  let writes = 0;
  let row = {
    ownerId: owner, revision: 1, status: 'draft', providerIds: [], leopardService,
    payload: { mode: 'sea', fields: { origin: 'Origin', destination: 'Destination', cargo: 'Cargo' },
      packages: [{ type: 'carton', measure: 'centimetre', mass: 'kilogram', count: '1',
        length: '30', width: '20', height: '10', gross: '5' }], services: [] },
  };
  const tx = {
    $queryRaw: async () => [],
    company: { findFirst: async ({ where, select }) => {
      assert.deepEqual(where.AND, [publicCompanyEligibility]);
      assert.deepEqual(where.organizationId, { not: owner });
      assert.deepEqual(where.categories, { some: { id: { in: ['CAT-12', 'CAT-17'] }, published: true } });
      assert.deepEqual(where.organization.memberships.some, { role: { not: 'member' },
        user: { accountType: 'serviceProvider', emailVerifiedAt: { not: null } } });
      assert.deepEqual(select, { organizationId: true });
      return eligible && where.id === company ? { organizationId: provider } : null;
    } },
    organization: { count: async ({ where }) => Number(where.id.in.includes(provider)) },
    freightRequest: {
      findFirst: async () => row,
      update: async ({ data }) => {
        writes++;
        assert.deepEqual(data.providerIds, [provider]);
        row = { ...row, ...result, providerIds: [provider] };
        return result;
      },
    },
  };
  const service = new FreightService({ $transaction: operation => operation(tx) }, { member: async (...args) => {
    assert.deepEqual(args, [tx, actor, owner, true]);
  } });
  return { result, writes: () => writes, submit: async body => service.submit(actor, owner, request, body) };
}

test('directory freight invite only exposes the submission status and safely replays', async () => {
  const { submit, result, writes } = fixture();
  const input = { revision: 1, providerCompanyId: company };
  assert.deepEqual(await submit(input), result);
  assert.deepEqual(await submit(input), result);
  assert.equal(writes(), 1);
});

test('directory freight invite rejects unavailable providers, mixed targets and Leopard requests', async () => {
  const { submit, writes } = fixture({ eligible: false });
  const input = { revision: 1, providerCompanyId: company };
  await assert.rejects(submit(input), error => error.getStatus() === 404);
  await assert.rejects(submit({ ...input, providerIds: [provider] }), error => error.getStatus() === 400);
  await assert.rejects(fixture({ leopardService: 'sea' }).submit(input), error => error.getStatus() === 400);
  assert.equal(writes(), 0);
});

test('existing freight callers can still submit explicit authorized-organization invite lists', async () => {
  const { submit, result } = fixture();
  assert.deepEqual(await submit({ revision: 1, providerIds: [provider] }), result);
});
