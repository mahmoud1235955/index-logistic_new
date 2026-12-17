const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { Database } = require('../dist/database');
const { digest } = require('../dist/identity/security');
const { ownerPublication } = require('../dist/imports/startup-publication');
const { PublicDirectoryController } = require('../dist/directory/public-directory.controller');
const { SearchService } = require('../dist/search/search.module');

test('disposable PostgreSQL: exact owner approval, public directory and search, non-destructive withdrawal', {
  skip: process.env.INDEX_OWNER_INTEGRATION !== '1',
}, async () => {
  const databaseUrl = process.env.DATABASE_URL;
  const target = new URL(databaseUrl);
  assert.equal(target.hostname, '127.0.0.1');
  assert.equal(target.pathname, '/index_owner_publication_test');
  const db = new Database({ databaseUrl });
  try {
    const owner = await db.user.create({ data: { email: 'owner-publication@example.test', name: 'Synthetic Owner',
      passwordHash: 'fixture-no-login', emailVerifiedAt: new Date(),
      staffFactor: { create: { encryptedSecret: Buffer.from('fixture'), enabledAt: new Date(), pendingUntil: new Date() } } } });
    const session = async accessToken => db.session.create({ data: { userId: owner.id, accessHash: digest(accessToken),
      accessExpiresAt: new Date(Date.now() + 300_000), expiresAt: new Date(Date.now() + 600_000), staffMfaAt: new Date() } });
    const accessToken = 'a'.repeat(43);
    await session(accessToken);
    const org = await db.organization.create({ data: { name: 'Synthetic isolated directory import' } });
    await db.country.upsert({ where: { code: 'EG' }, update: { published: false },
      create: { code: 'EG', nameAr: 'EG fixture', nameEn: 'EG fixture' } });
    await db.serviceCategory.update({ where: { id: 'CAT-02' }, data: { published: true } });
    const batch = await db.importBatch.create({ data: { organizationId: org.id, idempotencyKey: randomUUID(),
      requestHash: digest('fixture request'), contentHash: digest('fixture csv'), fileName: 'fixture.csv', fileSize: 60,
      source: 'Synthetic fixture', sourceReference: 'https://example.test/company', license: 'Synthetic fixture',
      createdBy: owner.id, appliedBy: owner.id, status: 'applied', rowCount: 1, createdCount: 1, headers: [] } });
    const company = await db.company.create({ data: { organizationId: org.id, countryCode: 'EG', importBatchId: batch.id,
      importRowNumber: 2, nameEn: 'Juhayna', nameAr: 'Synthetic company', normalizedName: 'juhayna',
      activityEn: 'Synthetic food export fixture', activityAr: 'Synthetic food export fixture',
      source: 'Synthetic fixture', sourceReference: 'https://example.test/company' } });
    const evidence = 'Synthetic isolated source evidence.';
    const rights = { source: 'https://example.test/evidence', evidenceHash: digest(evidence), evidence,
      basis: 'independentlyDocumentedFacts', decisionReference: 'Synthetic test only' };
    const manifest = { batchId: batch.id, companies: [{ id: company.id, revision: 1, sectorId: 'SEC-01',
      rights, privacy: 'publicExporterOnly' }], products: [{ slug: 'maize', nameAr: 'Synthetic maize', nameEn: 'Synthetic maize', rights }],
      countryRights: rights };
    const directory = new PublicDirectoryController(db, new SearchService(db));
    assert.equal((await directory.companies({ country: 'EG' })).data.length, 0);
    const { approvalHash } = await ownerPublication(db, owner.id, { action: 'preview', accessToken, manifest });
    const output = await ownerPublication(db, owner.id, { action: 'publish', accessToken, manifest, approvalHash });
    assert.deepEqual((await directory.companies({ country: 'EG', sector: 'SEC-01', category: 'CAT-02' })).data.map(row => row.id), [company.id]);
    assert.deepEqual((await directory.companies({ q: 'Juhayna' })).data.map(row => row.id), [company.id]);
    assert.equal((await directory.products({ q: 'maize', sector: 'SEC-01' })).data.length, 1);
    assert.equal((await directory.company(company.id)).source, 'Index Logistics owner-approved business facts');
    const secondToken = 'b'.repeat(43);
    await session(secondToken);
    await ownerPublication(db, owner.id, { action: 'withdraw', accessToken: secondToken,
      approvalId: output.approvalId, reason: 'Synthetic withdrawal acceptance' });
    assert.equal((await directory.companies({ q: 'Juhayna' })).data.length, 0);
    assert.equal((await directory.products({ q: 'maize' })).data.length, 0);
    await assert.rejects(directory.company(company.id), error => error.getStatus() === 404);
    assert.equal(await db.company.count({ where: { id: company.id, published: false, suspendedAt: { not: null } } }), 1);
    assert.equal(await db.product.count({ where: { slug: 'maize', published: false } }), 1);
    assert.equal(await db.billingAuditEvent.count({ where: { subject: output.approvalId } }), 2);
  } finally {
    await db.$disconnect();
  }
});
