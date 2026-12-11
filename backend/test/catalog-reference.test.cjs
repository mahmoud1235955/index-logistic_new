const assert = require('node:assert/strict');
const test = require('node:test');
const { CatalogReferenceController } = require('../dist/directory/catalog-reference.controller');

const id = '1409b9e1-e12e-4f24-a827-b1a383982ca1';
const columns = 'categoryId,slug,edition,titleEn,titleAr,summaryEn,summaryAr,scope,sourceTitle,sourceUrl,rightsReference,accessedOn,effectiveFrom,effectiveThrough,synthetic';
const sample = ['CAT-19', 'example', 'v1', 'Synthetic procedure', 'إجراء تجريبي', 'Demonstration only',
  'للاختبار', JSON.stringify({ country: ' EG ', service: ' ClearAnce ' }), 'Fixture',
  'https://example.test/reference', 'fixture only', '2026-01-01', '2026-01-01', '2099-12-31', 'false'];
const csv = rows => ({
  originalname: 'references.csv',
  buffer: Buffer.from([columns, ...rows.map(row => row.map(cell => `"${cell.replaceAll('"', '""')}"`).join(','))].join('\n')),
});

test('reference file preview and duplicate errors never publish or write; valid apply creates drafts', async () => {
  let inserts = [];
  const db = {
    $transaction: fn => fn(db),
    catalogReference: {
      findUnique: async () => null,
      createMany: async ({ data }) => { inserts = data; return { count: data.length }; },
    },
  };
  const access = { reviewer: async () => id };
  const references = new CatalogReferenceController(db, access);
  const preview = await references.upload('Bearer fixture', 'preview', csv([sample]));
  assert.equal(preview.valid, 1);
  assert.equal(preview.imported, 0);
  assert.equal(inserts.length, 0);
  const duplicate = await references.upload('Bearer fixture', 'apply', csv([sample, sample]));
  assert.deepEqual(duplicate.errors, [{ row: 3, code: 'DUPLICATE_REFERENCE' }]);
  assert.equal(inserts.length, 0);
  const badUrl = [...sample];
  badUrl[9] = 'https://username:password@example.test/source';
  const invalid = await references.upload('Bearer fixture', 'apply', csv([badUrl]));
  assert.deepEqual(invalid.errors, [{ row: 2, code: 'INVALID_REFERENCE_ROW', fields: ['sourceUrl'] }]);
  const applied = await references.upload('Bearer fixture', 'apply', csv([sample]));
  assert.equal(applied.imported, 1);
  assert.deepEqual(inserts[0].scope, { country: 'eg', service: 'clearance' });
  assert.equal(inserts[0].submittedById, id);
  assert.equal(inserts[0].status, undefined);
  assert.equal(inserts[0].reviewedById, undefined);
});

test('public pagination includes only active approved records with a safe field projection', async () => {
  let request;
  const references = new CatalogReferenceController({
    catalogReference: { findMany: async input => {
      request = input;
      return [{ id }, { id: '1409b9e1-e12e-4f24-a827-b1a383982ca2' }];
    } },
  }, {});
  const result = await references.browse({ category: 'CAT-19', limit: '1', scope: '{"country":"EG"}' });
  assert.deepEqual(result, { data: [{ id }], nextCursor: id });
  assert.equal(request.where.status, 'approved');
  assert.equal(request.where.category.published, true);
  assert.ok(request.where.effectiveThrough.gte instanceof Date);
  assert.deepEqual(request.where.AND, [{ scope: { path: ['country'], equals: 'eg' } }]);
  assert.equal(request.select.rightsReference, undefined);
  assert.equal(request.select.reviewedById, undefined);
  await assert.rejects(references.browse({ category: 'CAT-29', scope: '{"tracking":"private-number"}' }),
    error => error.getStatus() === 400);
});

test('approval requires independent review and rejects overlapping current versions', async () => {
  let changed;
  let conflict = true;
  const row = { categoryId: 'CAT-19', slug: 'example', synthetic: false,
    effectiveFrom: new Date('2026-01-01'), effectiveThrough: new Date('2099-12-31') };
  const db = {
    $queryRaw: async () => [],
    $transaction: fn => fn(db),
    catalogReference: {
      findFirst: async ({ where }) => { assert.deepEqual(where.submittedById, { not: id }); return row; },
      count: async () => conflict ? 1 : 0,
      updateMany: async input => { changed = input; return { count: 1 }; },
    },
  };
  const references = new CatalogReferenceController(db, { reviewer: async () => id });
  await assert.rejects(references.review('fixture', id, { decision: 'approved' }),
    error => error.getResponse().errorCode === 'OVERLAPPING_REFERENCE_EDITION');
  assert.equal(changed, undefined);
  conflict = false;
  await references.review('fixture', id, { decision: 'approved' });
  assert.deepEqual(changed.where.submittedById, { not: id });
  assert.equal(changed.data.status, 'approved');
  assert.equal(changed.data.reviewedById, id);
});
