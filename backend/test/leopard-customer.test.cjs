const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { customerMapping, rfqMapping, inbound, reference, LocalZohoMock } = require('../dist/freight/leopard-integration');
const { LeopardCustomerService, queueLeopardRequest } = require('../dist/freight/leopard-customer');

const code = expected => error => error.getStatus() === expected;
const id = randomUUID(), org = randomUUID(), customer = randomUUID(), reviewer = randomUUID();

test('Leopard mapping rejects undeclared fields and the mock consumes only stable event identifiers', () => {
  assert.equal(customerMapping.safeParse({ customerRef: reference('CUS', customer) }).success, true);
  assert.equal(customerMapping.safeParse({ customerRef: reference('CUS', customer), margin: '10' }).success, false);
  const rfq = { rfqRef: reference('RFQ', id), customerRef: reference('CUS', customer), mode: 'air',
    origin: 'Synthetic origin', destination: 'Synthetic destination', commodity: 'Synthetic sample', status: 'submitted' };
  assert.equal(rfqMapping.safeParse(rfq).success, true);
  assert.equal(rfqMapping.safeParse({ ...rfq, agentEmail: 'hidden' }).success, false);
  const mock = new LocalZohoMock();
  const event = { requestId: id, eventKey: 'rfq:2', kind: 'rfq' };
  assert.equal(mock.acknowledge(event), mock.acknowledge(event));
  assert.notEqual(mock.acknowledge(event), mock.acknowledge({ ...event, eventKey: 'rfq:3' }));
  assert.throws(() => mock.acknowledge({ ...event, kind: 'mail' }));
});

test('Leopard quotation and shipment projections reject internal rates, unknown modes and mixed data', () => {
  const payload = { rfqRef: reference('RFQ', id), quotationRef: 'SYNTHETIC-QUOTE', amount: '100', currency: 'USD',
    terms: 'Synthetic quotation terms', validUntil: '2030-01-01T00:00:00Z', status: 'offered' };
  const quote = { kind: 'quotation', eventKey: randomUUID(), payload };
  assert.equal(inbound.safeParse(quote).success, true);
  assert.equal(inbound.safeParse({ ...quote, payload: { ...payload, internalCost: '20' } }).success, false);
  const shipment = { kind: 'shipment', eventKey: randomUUID(), payload: { shipmentRef: 'SHIP-1', rfqRef: payload.rfqRef,
    mode: 'road', trackingRef: 'TRACK-1', status: 'inTransit', milestones: [{ status: 'booked', at: '2026-12-09T12:00:00Z' }] } };
  assert.equal(inbound.safeParse(shipment).success, true);
  assert.equal(inbound.safeParse({ ...shipment, payload: { ...shipment.payload, agent: 'private' } }).success, false);
});

function mockDb() {
  const records = new Map(), outbox = new Map();
  const tx = {
    $queryRaw: async () => [],
    freightRequest: { findFirst: async () => ({ ownerId: org, consentBy: customer, status: 'submitted' }) },
    membership: { count: async ({ where }) => Number(where.userId === customer) },
    leopardCustomerEvent: {
      findUnique: async ({ where }) => records.get(where.requestId_eventKey.eventKey),
      count: async ({ where }) => [...records.values()].filter(row =>
        row.kind === where.kind && (!where.eventKey || row.eventKey === where.eventKey)).length,
      create: async ({ data, select }) => {
        const row = { id: randomUUID(), ...data };
        records.set(data.eventKey, row);
        return select?.id ? { id: row.id } : row;
      },
    },
    leopardMockOutbox: {
      create: async ({ data }) => outbox.set(data.eventKey, data),
      createMany: async ({ data, skipDuplicates }) => {
        assert.equal(skipDuplicates, true);
        for (const row of data) if (!outbox.has(row.eventKey)) outbox.set(row.eventKey, row);
      },
    },
    userNotification: { createManyAndReturn: async () => [] },
  };
  return { tx, records, outbox, service: new LeopardCustomerService({ $transaction: operation => operation(tx) },
    { member: async () => {} }) };
}

test('Leopard support requires the consenting customer and a stable, conflict-safe event key', async () => {
  const { service, outbox, records, tx } = mockDb();
  const request = { eventKey: randomUUID(), subject: 'Synthetic ticket', message: 'Update the package description' };
  await assert.rejects(service.support(randomUUID(), org, id, request), code(404));
  await assert.rejects(service.support(customer, randomUUID(), id, request), code(404));
  const first = await service.support(customer, org, id, request);
  assert.deepEqual(first, await service.support(customer, org, id, request));
  await assert.rejects(service.support(customer, org, id, { ...request, message: 'Changed' }), code(409));
  await assert.rejects(async () => service.support(customer, org, id, { ...request, message: 'Call test@example.invalid' }), code(400));
  assert.equal(records.size, 1);
  await queueLeopardRequest(tx, id, 2);
  await queueLeopardRequest(tx, id, 2);
  assert.deepEqual([...outbox.values()].map(row => row.kind).sort(), ['customer', 'rfq', 'support']);
  assert.ok([...outbox.values()].every(row => !('payload' in row)));
});

test('Leopard reviewer publication enforces RFQ scope and safe replay without live provider activation', async () => {
  const { service } = mockDb();
  const previous = process.env.LEOPARD_REVIEWER_IDS;
  process.env.LEOPARD_REVIEWER_IDS = reviewer;
  try {
    const ticket = randomUUID();
    const reply = { kind: 'supportReply', eventKey: randomUUID(),
      payload: { ticketRef: ticket, message: 'Synthetic response', status: 'resolved' } };
    await assert.rejects(async () => service.publish(customer, id, reply), code(403));
    await assert.rejects(service.publish(reviewer, id, reply), code(404));
    await service.support(customer, org, id, { eventKey: ticket, subject: 'Synthetic issue', message: 'Need an update' });
    const response = await service.publish(reviewer, id, reply);
    assert.deepEqual(response, await service.publish(reviewer, id, reply));
    await assert.rejects(service.publish(reviewer, id, { ...reply, payload: { ...reply.payload, status: 'open' } }), code(409));
    await assert.rejects(async () => service.drainMock(reviewer), code(503));
  } finally {
    if (previous === undefined) delete process.env.LEOPARD_REVIEWER_IDS;
    else process.env.LEOPARD_REVIEWER_IDS = previous;
  }
});

test('Leopard expired quotations withhold old commercial terms on direct API reads', async () => {
  const { tx, service } = mockDb();
  tx.leopardCustomerEvent.findFirst = async ({ where }) => where.kind === 'quotation' ? { payload: {
    rfqRef: reference('RFQ', id), quotationRef: 'SYNTHETIC-QUOTE', amount: '100', currency: 'USD',
    validUntil: '2020-01-01T00:00:00Z', terms: 'Expired commercial terms', status: 'offered',
  } } : null;
  tx.leopardCustomerEvent.findMany = async () => [];
  tx.leopardCustomerDocument = { findMany: async () => [] };
  tx.leopardRequestUpdate = { findMany: async () => [] };
  const response = await service.detail(customer, org, id);
  assert.deepEqual(response.quotation, { quotationRef: 'SYNTHETIC-QUOTE', status: 'expired' });
});
