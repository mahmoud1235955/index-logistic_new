const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { unzipSync, zipSync, strToU8 } = require('fflate');
const { Database } = require('../dist/database');
const { TradeExplorerImportController } = require('../dist/directory/trade-explorer-import.controller');
const { TradeExplorerService } = require('../dist/directory/trade-explorer.controller');

const hasCode = code => error => error.getResponse().errorCode === code;
const csv = (headers, rows) => ({
  originalname: 'synthetic.csv',
  buffer: Buffer.from([headers.join(','), ...rows.map(row => row.join(','))].join('\n')),
});
function xlsx(headers, rows) {
  const files = unzipSync(readFileSync(join(__dirname, '../templates/reference-import/hs-codes.xlsx')));
  const written = [headers, ...rows].map((row, index) => {
    const number = index + 1;
    return `<row r="${number}">${row.map((value, column) =>
      `<c r="${String.fromCharCode(65 + column)}${number}" t="inlineStr"><is><t>${value}</t></is></c>`).join('')}</row>`;
  }).join('');
  files['xl/worksheets/sheet1.xml'] = strToU8(
    `<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>${written}</sheetData></worksheet>`);
  return { originalname: 'synthetic.xlsx', buffer: Buffer.from(zipSync(files)) };
}

test('reviewed trade is directional and paginated, while company evidence preserves M7 privacy', async () => {
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/);
  const db = new Database({ databaseUrl });
  const explore = new TradeExplorerService(db);
  const reviewer = actor => db.user.create({ data: { email: randomUUID() + '@example.test', name: actor,
    passwordHash: 'synthetic', directoryReviewer: true } });
  const importer = new TradeExplorerImportController(db, { identifyStaff: async (userId, mfa) => {
    assert.equal(mfa, true);
    return { userId };
  } });
  const label = randomUUID().slice(0, 8);
  try {
    const [submitter, approver] = await Promise.all([reviewer('Synthetic submitter'), reviewer('Synthetic approver')]);
    const countries = [
      { code: 'XH', nameEn: 'Synthetic origin', nameAr: 'منشأ اختباري', region: 'Africa', published: true },
      { code: 'XJ', nameEn: 'Synthetic destination', nameAr: 'وجهة اختبارية', region: 'Asia', published: true },
    ];
    await Promise.all(countries.map(row => db.country.upsert({ where: { code: row.code }, create: row, update: row })));
    assert.equal((await explore.countries({ q: 'XH', region: 'Africa' })).data[0].code, 'XH');
    assert.deepEqual((await explore.countries({ q: 'XH', region: 'Asia' })).data, []);
    const product = await db.product.create({ data: { slug: 'synthetic-' + label, nameEn: 'Synthetic grain ' + label,
      nameAr: 'حبوب اختبارية', published: true, reviewedAt: new Date(), source: 'Synthetic fixture', sourceReference: 'Synthetic',
      sectors: { connect: { id: 'SEC-01' } } } });
    const [originHs, destinationHs] = await Promise.all(countries.map(({ code }) =>
      db.hsCode.create({ data: { countryCode: code, system: 'HS', edition: 'Synthetic ' + label, code: '120100',
        nameEn: 'Synthetic grain', nameAr: 'حبوب اختبارية', source: 'Synthetic', sourceReference: 'Synthetic',
        published: true, effectiveFrom: new Date('2020-01-01'), classifications: { create: {
          productId: product.id, confirmed: true, sourceReference: 'Synthetic', reviewedAt: new Date(),
        } } } })));
    const headers = ['type', 'reporterCode', 'direction', 'originCode', 'destinationCode', 'productId', 'hsCodeId',
      'periodStart', 'periodEnd', 'value', 'currency', 'quantity', 'unit', 'Attribution'];
    const rows = Array.from({ length: 21 }, (_, index) => ['national', 'XJ', 'import', 'XH', 'XJ', product.id,
      destinationHs.id, '2024-01-01', '2024-12-31', '5000', 'USD', '200', 'kg', 'Synthetic source ' + index]);
    rows.push(['national', 'XH', 'export', 'XH', 'XJ', product.id, originHs.id, '2024-01-01', '2024-12-31',
      '4900', 'USD', '200', 'kg', 'Synthetic source']);
    const mapping = JSON.stringify(Object.fromEntries(headers.map(header => [header === 'Attribution' ? 'source' : header, header])));
    await assert.rejects(importer.stage(submitter.id, csv(headers, [rows[0], rows[0]]), mapping, 'Synthetic license'), hasCode('DUPLICATE_TRADE_ROWS'));
    const batch = await importer.stage(submitter.id, csv(headers, rows), mapping, 'Synthetic license');
    const filters = { product: product.id, q: label, hs: '1201', sector: 'SEC-01', year: '2024', partner: 'XH' };
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'products', filters)).data, []);
    await assert.rejects(importer.review(submitter.id, batch.id, { action: 'approve', licensed: true }), hasCode('INDEPENDENT_REVIEW_REQUIRED'));
    await assert.rejects(importer.review(approver.id, batch.id, { action: 'approve' }), hasCode('INVALID_INPUT'));
    await importer.review(approver.id, batch.id, { action: 'approve', licensed: true });
    assert.deepEqual((await explore.countries({ q: 'XJ', forage: 'maize', flow: 'import' })).data, []);
    await db.product.update({ where: { id: product.id }, data: { nameEn: 'Corn (maize)' } });
    assert.deepEqual((await explore.countries({ q: 'XJ', forage: 'maize', flow: 'import' })).data.map(row => row.code), ['XJ']);
    assert.deepEqual((await explore.countries({ q: 'XH', forage: 'maize', flow: 'export' })).data.map(row => row.code), ['XH']);
    assert.deepEqual((await explore.countries({ q: 'XH', forage: 'maize', flow: 'import' })).data, []);
    assert.deepEqual((await explore.countries({ q: 'XJ', forage: 'alfalfa', flow: 'import' })).data, []);
    await db.product.update({ where: { id: product.id }, data: { nameEn: 'Synthetic grain ' + label } });
    const first = await explore.dashboard('XJ', 'import', 'products', filters);
    assert.equal(first.data.length, 20);
    assert.equal(first.data[0].value.toString(), '5000');
    assert.equal(first.data[0].hsCode.code, '120100');
    const second = await explore.dashboard('XJ', 'import', 'products', { ...filters, after: first.nextCursor });
    assert.equal(second.data.length, 1);
    assert.ok(!first.data.some(row => row.id === second.data[0].id));
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'partners', filters)).data.map(row => row.code), ['XH']);
    assert.equal((await explore.dashboard('XH', 'export', 'products', { product: product.id, partner: 'XJ' })).data.length, 1);
    assert.deepEqual((await explore.dashboard('XJ', 'export', 'products', filters)).data, []);
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'companies', filters)).data, []);

    async function company(role, code) {
      const organization = await db.organization.create({ data: { name: 'Synthetic organization ' + label,
        commercialProfile: { create: { role, approvedAt: new Date() } } } });
      const name = 'Synthetic ' + role + ' ' + label;
      return db.company.create({ data: { organizationId: organization.id, countryCode: code, nameAr: name, nameEn: name,
        normalizedName: name.toLowerCase(), activityAr: 'Synthetic activity', activityEn: 'Synthetic activity',
        source: 'Synthetic', sourceReference: 'Synthetic', published: true, reviewStatus: 'verified', reviewedAt: new Date(),
        reviewedBy: approver.id, publicReviewReference: 'Synthetic', contactEmail: 'private@example.test' } });
    }
    const [buyer, seller] = await Promise.all([company('importer', 'XJ'), company('supplier', 'XH')]);
    const author = await reviewer('Synthetic importer member');
    await db.membership.create({ data: { organizationId: buyer.organizationId, userId: author.id } });
    await db.communityConsent.create({ data: { userId: author.id, version: 'm3-local-v1', posting: true, contact: true } });
    const contactPost = await db.communityPost.create({ data: { organizationId: buyer.organizationId, authorId: author.id,
      kind: 'question', title: 'Synthetic protected profile', description: 'Synthetic question', countryCode: 'XJ', published: true } });
    const supplierAuthor = await reviewer('Synthetic supplier member');
    await db.membership.create({ data: { organizationId: seller.organizationId, userId: supplierAuthor.id } });
    await db.communityConsent.create({ data: { userId: supplierAuthor.id, version: 'm3-local-v1', posting: true, contact: true } });
    const offer = await db.communityPost.create({ data: { organizationId: seller.organizationId, authorId: supplierAuthor.id,
      kind: 'offer', title: 'Synthetic offer', description: 'Synthetic offer', countryCode: 'XH', published: true } });
    const evidenceHeaders = ['type', 'originCode', 'destinationCode', 'productId', 'hsCodeId', 'companyId', 'companyRole',
      'observedOn', 'source', 'sourceReference', 'postId'];
    const evidenceRows = [buyer, seller].map((entry, index) => ['company', 'XH', 'XJ', product.id, destinationHs.id, entry.id,
      index ? 'supplier' : 'importer', '2024-06-18', 'Synthetic evidence', 'Synthetic reference', index ? offer.id : contactPost.id]);
    const evidenceBatch = await importer.stage(submitter.id, xlsx(evidenceHeaders, evidenceRows), '{}', 'Synthetic license');
    await importer.review(approver.id, evidenceBatch.id, { action: 'approve', licensed: true });
    const companies = (await explore.dashboard('XJ', 'import', 'companies', filters)).data;
    assert.equal(companies.length, 2);
    const protectedRow = companies.find(row => row.role === 'importer');
    assert.equal(protectedRow.protectedImporter, true);
    assert.equal(protectedRow.company, undefined);
    assert.equal(protectedRow.source, undefined);
    assert.equal(protectedRow.communityPostId, contactPost.id);
    assert.doesNotMatch(JSON.stringify(companies), /private@example\.test|Synthetic importer/);
    assert.equal(companies.find(row => row.role === 'supplier').company.id, seller.id);
    assert.equal(companies.find(row => row.role === 'supplier').communityPostId, offer.id);
    const searched = (await explore.dashboard('XJ', 'import', 'companies', { ...filters, activity: 'Synthetic', verification: 'verified' })).data;
    assert.deepEqual(searched.map(row => row.company.id), [seller.id]);
    assert.equal((await explore.dashboard('XJ', 'import', 'companies', { ...filters, role: 'importer' })).data[0].company, undefined);
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'companies', { ...filters, role: 'importer', company: 'Synthetic' })).data, []);
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'companies', { ...filters, role: 'supplier', company: 'Synthetic' })).data.map(row => row.company.id), [seller.id]);
    await db.communityConsent.update({ where: { userId: author.id }, data: { contact: false } });
    const withdrawn = (await explore.dashboard('XJ', 'import', 'companies', filters)).data.find(row => row.role === 'importer');
    assert.equal(withdrawn.communityPostId, undefined);
    await importer.review(approver.id, evidenceBatch.id, { action: 'revoke' });
    assert.deepEqual((await explore.dashboard('XJ', 'import', 'companies', filters)).data, []);
    assert.equal((await explore.dashboard('XJ', 'import', 'products', filters)).data.length, 20);
  } finally {
    await db.$disconnect();
  }
});
