const assert = require('node:assert/strict');
const {test} = require('node:test');
const {syntheticCatalogFixtures} = require('../dist/taxonomy/synthetic-catalog-fixtures');

test('functional fixture plan covers the 35 catalog IDs, six markets and eight sectors', () => {
  const rows = syntheticCatalogFixtures;
  assert.deepEqual(rows.map(row => row.categoryId), Array.from({length:35},(_,i)=>'CAT-'+String(i+1).padStart(2,'0')));
  assert.equal(new Set(rows.map(row=>row.key)).size,35);
  assert.equal(new Set(rows.map(row=>row.countryCode)).size,6);
  assert.equal(new Set(rows.map(row=>row.sectorId)).size,8);
  assert.deepEqual(rows.filter(row=>row.protectedImporter).map(row=>row.categoryId),['CAT-01']);
  assert(rows.every(row=>row.nameEn.startsWith('Synthetic ') && row.nameAr.includes('اصطناعي')));
});
