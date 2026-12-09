const assert = require('node:assert/strict');
const base = 'http://127.0.0.1:3000/api/v1/';
const resource = '00000000-0000-4000-a000-000000000000';

async function request(route, status, method = 'GET') {
  const response = await fetch(base + route, { method, signal: AbortSignal.timeout(5000) });
  assert.equal(response.status, status, route);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  return response.json();
}

async function verify() {
  await request('health/ready', 200);
  const { data: countries } = await request('trade-explorer/countries', 200);
  assert.deepEqual(countries.map(row => row.code).sort(), ['AE', 'CN', 'DE', 'EG', 'SA', 'US']);
  const us = await request('trade-explorer/countries?q=United%20States', 200);
  assert.deepEqual(us.data.map(row => row.code), ['US']);
  for (let index = 1; index <= 35; index++) {
    const category = 'CAT-' + String(index).padStart(2, '0');
    const label = 'Synthetic catalog fixture ' + category;
    const page = await request('directory/companies?category=' + category + '&q=' + encodeURIComponent(label), 200);
    const matches = page.data.filter(row => row.nameEn === label);
    assert.equal(matches.length, index === 1 ? 0 : 1, category);
    if (matches.length) {
      assert.equal(matches[0].reviewStatus, 'reviewed');
      assert.match(matches[0].source, /^Synthetic /);
      assert.equal(matches[0].contactEmail, undefined);
    }
  }
  const offers = await request('community/posts?kind=offer&product=Corn&country=US', 200);
  assert.ok(offers.data.every(row => !['Synthetic expired offer', 'Synthetic withdrawn offer'].includes(row.title)));
  const expected = ['Alfalfa', 'Corn', 'Furniture', 'Grapes', 'Soybean Meal'];
  for (const direction of ['import', 'export']) {
    const path = `trade-explorer/countries/EG/${direction}/products`;
    const first = await request(path, 200);
    assert.equal(first.data.length, 20);
    assert.ok(first.nextCursor);
    const rows = [...first.data];
    const cursors = new Set();
    let cursor = first.nextCursor;
    while (cursor) {
      assert.ok(!cursors.has(cursor), 'Pagination cursor must advance');
      cursors.add(cursor);
      const page = await request(path + '?after=' + cursor, 200);
      assert.ok(page.data.length);
      rows.push(...page.data);
      cursor = page.nextCursor;
    }
    assert.equal(rows.length, 50);
    assert.equal(new Set(rows.map(row => row.id)).size, rows.length);
    assert.deepEqual([...new Set(rows.map(row => row.product.nameEn))].sort(), expected);
    assert.ok(rows.every(row => row[direction === 'import' ? 'destination' : 'origin'].code === 'EG'));
    const filtered = await request(path + '?partner=US&hs=1005&q=Corn&year=2025', 200);
    assert.equal(filtered.data.length, 1);
    assert.equal(filtered.data[0].product.nameEn, 'Corn');
    assert.equal(filtered.data[0].hsCode.code, '100590');
    assert.match(filtered.data[0].source, /^Synthetic /);
    const partners = await request(`trade-explorer/countries/EG/${direction}/partners`, 200);
    assert.deepEqual(partners.data.map(row => row.code).sort(), ['AE', 'CN', 'DE', 'SA', 'US']);
  }
  const companies = 'trade-explorer/countries/EG/import/companies?partner=US&q=Corn';
  const importer = (await request(companies + '&role=importer', 200)).data[0];
  assert.equal(importer.protectedImporter, true);
  assert.equal(importer.company, undefined);
  assert.equal(importer.source, undefined);
  assert.equal((await request(companies + '&role=importer&company=Synthetic', 200)).data.length, 0);
  assert.equal((await request(companies + '&role=supplier', 200)).data.length, 1);
  for (const route of ['trade-explorer/admin/batches', 'billing/admin', 'community/disclosures/review',
    'community/review/reports', 'notifications/templates', 'leopard/admin/requests']) {
    await request(route, 401);
  }
  await request('billing/paymob/processed', 503, 'POST');
  await request('billing/native/google-play/verify', 503, 'POST');
  await request(`billing/organizations/${resource}/checkout`, 503, 'POST');
  await request(`billing/admin/orders/${resource}/reconcile`, 503, 'POST');
  console.log('Functional API fixtures, privacy and direct transaction restrictions verified.');
}

verify().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
