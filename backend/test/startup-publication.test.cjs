const assert = require('node:assert/strict');
const { createHash, randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { startupOwnerId } = require('../dist/imports/startup-publication-config');
const { ownerPublication } = require('../dist/imports/startup-publication');
const { ImportsService } = require('../dist/imports/imports.service');

const owner = randomUUID();
const rowId = randomUUID();
const batchId = randomUUID();
const accessToken = 'A'.repeat(43);
const digest = text => createHash('sha256').update(text).digest('hex');
const hasCode = code => error => error.getResponse?.().errorCode === code;
const evidence = 'Synthetic test evidence for independently documented business facts.';
const rights = { source: 'https://example.test/evidence', evidenceHash: digest(evidence), evidence,
  basis: 'independentlyDocumentedFacts', decisionReference: 'Synthetic test rights decision' };
const makeManifest = () => ({
  batchId, countryRights: rights, companies: [{ id: rowId, revision: 1, sectorId: 'SEC-01', rights, privacy: 'publicExporterOnly' }],
  products: [{ slug: 'maize', nameAr: 'Maize fixture', nameEn: 'Maize fixture', rights }],
});

function fixture() {
  const row = { id: rowId, nameEn: 'Juhayna', nameAr: 'Synthetic test listing', countryCode: 'EG',
    activityAr: 'Synthetic activity', activityEn: 'Synthetic activity', revision: 1, published: false, suspendedAt: null,
    reviewStatus: 'unverified', categories: [], sectors: [], products: [], importerDisclosure: null,
    _count: { branches: 0, claims: 0, tradeEvidence: 0, quoteInteractionReviews: 0 } };
  const batch = { id: batchId, status: 'applied', allowPublication: false, organizationId: randomUUID(), createdCount: 1 };
  const country = { code: 'EG', nameAr: 'EG fixture', nameEn: 'EG fixture', published: false };
  const audits = [];
  const writes = [];
  const products = [];
  const session = { id: randomUUID(), staffMfaAt: new Date() };
  const tx = {
    $queryRaw: async () => [],
    session: { findFirst: async ({ where }) => where.userId === owner && where.accessHash === digest(accessToken) &&
      session.staffMfaAt > where.staffMfaAt.gt ? { ...session } : null },
    billingAuditEvent: {
      create: async ({ data }) => audits.push(data),
      findFirst: async ({ where }) => audits.find(entry => {
        if (where.details) return entry.actorId === where.actorId && entry.details.mfa.sessionId === where.details.equals;
        return entry.subject === where.subject && entry.action === where.action && (!where.actorId || entry.actorId === where.actorId);
      }),
    },
    importBatch: { findUnique: async () => batch, update: async ({ data }) => { writes.push('batch'); Object.assign(batch, data); } },
    commercialProfile: { findUnique: async () => null },
    country: { findUnique: async () => country, update: async ({ data }) => { writes.push('country'); Object.assign(country, data); } },
    sector: { count: async () => 1 },
    serviceCategory: { findUnique: async () => ({ published: true }) },
    company: {
      findMany: async () => [{ ...row }],
      update: async ({ data }) => { writes.push('company'); Object.assign(row, data); },
      updateMany: async ({ data }) => { writes.push('company'); Object.assign(row, data); },
    },
    product: {
      count: async () => products.length,
      create: async ({ data }) => { const product = { id: randomUUID(), ...data }; products.push(product); return { id: product.id, slug: product.slug }; },
      findMany: async () => products.map(({ id, published }) => ({ id, published })),
      updateMany: async ({ data }) => products.forEach(row => Object.assign(row, data)),
    },
  };
  return { row, session, tx, writes, products, audits,
    db: { $transaction: async (work, options) => { assert.equal(options.isolationLevel, 'Serializable'); return work(tx); } } };
}

test('startup owner config is default-off and refuses nonproduction or unauthorized database targets', () => {
  const env = { INDEX_STARTUP_PUBLICATION: '1', NODE_ENV: 'production', INDEX_CONTAINER: '1',
    INDEX_STARTUP_OWNER_ID: owner, DATABASE_URL: 'postgresql://app:example@db/index_logistics_production' };
  assert.equal(startupOwnerId(env, 'production'), owner);
  assert.equal(startupOwnerId(env, 'functional'), undefined);
  for (const overrides of [{ INDEX_STARTUP_PUBLICATION: '0' }, { INDEX_PRIVATE_REVIEW: '1' }, { INDEX_FUNCTIONAL_TEST: '1' },
    { DATABASE_URL: env.DATABASE_URL.replace('index_logistics_production', 'index_private_review') }]) {
    assert.equal(startupOwnerId({ ...env, ...overrides }, 'production'), undefined);
  }
});

test('owner preview is read-only and rejects missing, stale or wrong-owner MFA', async () => {
  const f = fixture();
  const input = { action: 'preview', accessToken, manifest: makeManifest() };
  await assert.rejects(ownerPublication(f.db, randomUUID(), input), hasCode('FRESH_OWNER_MFA_REQUIRED'));
  f.session.staffMfaAt = new Date(Date.now() - 301_000);
  await assert.rejects(ownerPublication(f.db, owner, input), hasCode('FRESH_OWNER_MFA_REQUIRED'));
  f.session.staffMfaAt = new Date();
  assert.match((await ownerPublication(f.db, owner, input)).approvalHash, /^[a-f0-9]{64}$/);
  assert.deepEqual(f.writes, []);
  assert.deepEqual(f.audits, []);
});

test('changed payloads, invalid evidence, protected importers, and held names fail closed', async () => {
  const f = fixture();
  const manifest = makeManifest();
  const input = { action: 'preview', accessToken, manifest };
  const { approvalHash } = await ownerPublication(f.db, owner, input);
  f.row.activityEn = 'Changed after preview';
  await assert.rejects(ownerPublication(f.db, owner, { ...input, action: 'publish', approvalHash }),
    hasCode('OWNER_APPROVAL_PAYLOAD_CHANGED'));
  const badEvidence = { ...rights, evidence: 'Changed unverified evidence' };
  await assert.rejects(ownerPublication(f.db, owner, { ...input, manifest: { ...manifest, countryRights: badEvidence } }),
    error => error.getStatus() === 400);
  f.row.categories = [{ id: 'CAT-01' }];
  await assert.rejects(ownerPublication(f.db, owner, input), hasCode('OWNER_COMPANY_NOT_ELIGIBLE'));
  f.row.categories = [];
  for (const name of ['Fresh Electric', 'Green Agro']) {
    f.row.nameEn = name;
    await assert.rejects(ownerPublication(f.db, owner, input), hasCode('OWNER_COMPANY_NOT_ELIGIBLE'));
  }
  f.row.nameEn = 'Juhayna';
  f.tx.commercialProfile.findUnique = async () => ({ role: 'importer' });
  await assert.rejects(ownerPublication(f.db, owner, input), hasCode('OWNER_BATCH_REQUIRES_INFORMATIONAL_LISTINGS'));
  assert.deepEqual(f.writes, []);
});

test('approval is labeled owner approval and withdrawal hides rows without deleting them', async () => {
  const f = fixture();
  const input = { accessToken, manifest: makeManifest() };
  const preview = await ownerPublication(f.db, owner, { ...input, action: 'preview' });
  const result = await ownerPublication(f.db, owner, { ...input, action: 'publish', approvalHash: preview.approvalHash });
  assert.equal(f.row.published, true);
  assert.equal(f.products[0].published, true);
  assert.equal(f.row.reviewStatus, 'reviewed');
  assert.equal(f.audits[0].details.policy, 'startup-owner-public-directory-v1');
  assert.equal(f.audits[0].details.approvalHash, preview.approvalHash);
  const withdraw = { action: 'withdraw', accessToken, approvalId: result.approvalId, reason: 'Synthetic takedown verification' };
  await assert.rejects(ownerPublication(f.db, owner, withdraw), hasCode('OWNER_MFA_ALREADY_USED'));
  f.session.id = randomUUID();
  assert.deepEqual(await ownerPublication(f.db, owner, withdraw),
    { approvalId: result.approvalId, companiesSuspended: 1, productsUnpublished: 1 });
  assert.equal(f.row.published, false);
  assert.ok(f.row.suspendedAt);
  assert.equal(f.products[0].published, false);
  assert.equal(f.audits[1].action, 'startupOwnerWithdrawn');
});

test('existing import path still rejects the batch owner as independent approver', async () => {
  const batch = { id: batchId, organizationId: randomUUID(), createdBy: owner, status: 'applied' };
  const tx = { importBatch: { findUnique: async () => batch, findFirst: async () => batch }, $queryRaw: async () => [] };
  const service = new ImportsService({ $transaction: work => work(tx) }, {});
  await assert.rejects(service.approve(batchId, owner, { reference: 'Synthetic reference', publicSource: 'Synthetic source' }),
    hasCode('INDEPENDENT_REVIEW_REQUIRED'));
});
