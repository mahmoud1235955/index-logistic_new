const assert = require('node:assert/strict');
const test = require('node:test');
const { CalculatorRuleImportController } = require('../dist/calculators/calculator-rule-import.controller');

const submitter = '1409b9e1-e12e-4f24-a827-b1a383982ca1';
const reviewer = '1409b9e1-e12e-4f24-a827-b1a383982ca2';
const id = '1409b9e1-e12e-4f24-a827-b1a383982ca3';
const header = 'kind,version,effectiveFrom,effectiveThrough,sourceTitle,sourceUrl,sourceEdition,accessedOn,rightsReference,synthetic,scope,data';
const values = [
  'cbam', '1', '2025-01-01', '2099-12-31', 'Fixture', 'https://example.test/rules',
  '1', '2025-01-01', 'fixture only', 'false',
  JSON.stringify({ origin: 'EG', cnCode: '12345678', method: 'fixture', boundary: 'fixture' }),
  JSON.stringify({ factor: '1.01', unit: 'tCO2e/t', methodology: 'Test only' }),
];
const csv = rows => ({
  originalname: 'rules.csv',
  buffer: Buffer.from([header, ...rows.map(row => row.map(cell => '"' + cell.replaceAll('"', '""') + '"').join(','))].join('\n')),
});

test('calculator imports preview and reject duplicates before writing unpublished drafts', async () => {
  const writes = [];
  const db = {
    $transaction: fn => fn(db),
    calculatorRule: {
      findUnique: async () => null,
      createMany: async ({ data }) => { writes.push(...data); return { count: data.length }; },
    },
  };
  const controller = new CalculatorRuleImportController(db, { reviewer: async () => submitter });
  assert.equal((await controller.import(undefined, 'preview', csv([values]))).imported, 0);
  const duplicate = await controller.import(undefined, 'apply', csv([values, values]));
  assert.deepEqual(duplicate.errors, [{ row: 3, code: 'DUPLICATE_CALCULATOR_RULE' }]);
  assert.equal(writes.length, 0);
  assert.equal((await controller.import(undefined, 'apply', csv([values]))).imported, 1);
  assert.equal(writes[0].submittedBy, submitter);
  assert.equal(writes[0].verifiedAt, undefined);
});

test('calculator approval enforces a separate reviewer and prohibits overlapping editions', async () => {
  let overlap = 1;
  const writes = [];
  const db = {
    $transaction: fn => fn(db),
    $queryRaw: async () => [],
    calculatorRule: {
      findFirst: async () => ({
        submittedBy: submitter, kind: 'cbam', scopeHash: 'scope',
        effectiveFrom: new Date('2025-01-01'), effectiveThrough: new Date('2099-12-31'),
        accessedAt: new Date('2025-01-01'), verifiedAt: null, synthetic: false,
      }),
      count: async () => overlap,
      updateMany: async entry => { writes.push(entry); return { count: 1 }; },
    },
  };
  const controller = new CalculatorRuleImportController(db, { reviewer: async token => token });
  const approval = { decision: 'approve' };
  await assert.rejects(controller.review(submitter, id, approval));
  await assert.rejects(controller.review(reviewer, id, approval));
  assert.equal(writes.length, 0);
  overlap = 0;
  await controller.review(reviewer, id, approval);
  assert.equal(writes[0].data.verifiedBy, reviewer);
  await controller.review(reviewer, id, { decision: 'reject' });
  assert.equal(writes[1].where.verifiedAt, null);
  assert.ok(writes[1].data.revokedAt instanceof Date);
});
