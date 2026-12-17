const assert = require('node:assert/strict');
const { test } = require('node:test');
const config = require('../dist/config');
const { ImportsService } = require('../dist/imports/imports.service');
const { PublicDirectoryController } = require('../dist/directory/public-directory.controller');

const uuid = '12345678-1234-4234-8234-123456789012';
const second = '12345678-1234-4234-8234-123456789013';
const privateEnv = {
  INDEX_PRIVATE_REVIEW: '1', INDEX_CONTAINER: '1', NODE_ENV: 'production',
  DATABASE_URL: 'postgresql://index_review_app:example@db:5432/index_private_review',
};
test('private review requires the explicit flag, private database and production image', () => {
  assert.equal(config.privateReviewEnabled(privateEnv, 'production'), true);
  assert.equal(config.privateReviewEnabled(privateEnv, 'functional'), false);
  for (const change of [{ INDEX_PRIVATE_REVIEW: '0' }, { INDEX_FUNCTIONAL_TEST: '1' }, {
    DATABASE_URL: privateEnv.DATABASE_URL.replace('index_private_review', 'index_logistics'),
  }, { DATABASE_URL: privateEnv.DATABASE_URL + '?host=other' }]) {
    assert.equal(config.privateReviewEnabled({ ...privateEnv, ...change }, 'production'), false);
  }
});

function imports(tx, overrides = {}) {
  const batch = { id: uuid, organizationId: uuid, status: 'applied', allowPublication: false,
    createdBy: 'creator', appliedBy: 'applier', createdCount: 1, ...overrides };
  const store = { ...tx, $queryRaw: async () => [], importBatch: {
    findUnique: async () => batch, findFirst: async () => batch,
    update: async ({ data }) => Object.assign(batch, data),
  } };
  return new ImportsService({ $transaction: work => work(store) }, { member: async () => {} });
}
const hasCode = code => error => error.getResponse?.().errorCode === code;

test('rights require exact row coverage and do not publish; the rights reviewer cannot approve', async t => {
  t.mock.method(config, 'privateReviewEnabled', () => true);
  let rights;
  const service = imports({
    company: { findMany: async () => [{ id: uuid, revision: 2 }] },
    billingAuditEvent: {
      create: async ({ data }) => { rights = data; },
      findFirst: async () => rights,
    },
  });
  const rows = [{ companyId: uuid, reference: 'Verified documented reuse terms' }];
  await assert.rejects(service.determineSourceRights(uuid, 'creator', { rows }), hasCode('INDEPENDENT_REVIEW_REQUIRED'));
  await assert.rejects(service.determineSourceRights(uuid, 'rights', {
    rows: [{ ...rows[0], companyId: second }],
  }), hasCode('IMPORT_RIGHTS_COVERAGE_REQUIRED'));
  const result = await service.determineSourceRights(uuid, 'rights', { rows });
  assert.equal(result.status, 'applied');
  assert.equal(rights.actorId, 'rights');
  await assert.rejects(service.approve(uuid, 'rights', {
    reference: 'Separate approval', publicSource: 'Official source',
  }), hasCode('INDEPENDENT_REVIEW_REQUIRED'));
});

test('reconciliation refuses removing importer protection', async t => {
  t.mock.method(config, 'privateReviewEnabled', () => true);
  const service = imports({
    company: { findFirst: async () => ({ organization: { commercialProfile: { secondaryRole: 'importer' } } }) },
    commercialProfile: { findUnique: async () => ({ role: 'supplier', secondaryRole: null, approvedAt: new Date() }) },
  });
  await assert.rejects(service.reconcile(uuid, uuid, 'reviewer', {
    organizationId: second, representationEvidenceId: uuid, roles: ['supplier'],
    categoryIds: ['CAT-02'], sectorIds: ['SEC-01'], productIds: [uuid], reference: 'Company evidence',
  }), hasCode('IMPORTER_PRIVACY_CLASSIFICATION_REQUIRED'));
});

test('directory combines product, category and sector filters with importer exclusion', async () => {
  let predicate;
  const controller = new PublicDirectoryController({ company: {
    findMany: async ({ where }) => { predicate = where; return []; },
  }, publicBusinessProfile: { findMany: async () => [] } }, {});
  await controller.companies({ product: uuid, sector: 'SEC-01', category: 'CAT-02' });
  assert.deepEqual(predicate.products, { some: { id: uuid, published: true } });
  assert.deepEqual(predicate.categories, { some: { id: 'CAT-02', published: true } });
  assert.deepEqual(predicate.sectors, { some: { id: 'SEC-01' } });
  assert.equal(predicate.published, true);
  assert.equal(predicate.organization.OR[1].commercialProfile.is.role.not, 'importer');
});

test('verified reconciliation writes mappings and an audit event without publishing', async t => {
  t.mock.method(config, 'privateReviewEnabled', () => true);
  let update;
  let audit;
  const service = imports({
    company: {
      findFirst: async () => ({ organizationId: uuid, organization: { commercialProfile: null } }),
      update: async ({ data }) => { update = data; return { id: uuid, revision: 2 }; },
    },
    commercialProfile: { findUnique: async () => ({ role: 'importer', secondaryRole: null, approvedAt: new Date() }) },
    representationEvidence: { findFirst: async () => ({ applicantId: 'applicant' }) },
    membership: { findUnique: async ({ where }) =>
      where.organizationId_userId.userId === 'applicant' ? { role: 'owner' } : null },
    billingAuditEvent: { create: async ({ data }) => { audit = data; } },
  });
  await service.reconcile(uuid, uuid, 'reviewer', {
    organizationId: second, representationEvidenceId: uuid, roles: ['importer'],
    categoryIds: ['CAT-01'], sectorIds: ['SEC-01'], productIds: [uuid], reference: 'Verified representation evidence',
  });
  assert.equal(update.organizationId, second);
  assert.deepEqual(update.categories.set, [{ id: 'CAT-01' }]);
  assert.deepEqual(update.products.set, [{ id: uuid }]);
  assert.equal(update.published, undefined);
  assert.equal(audit.action, 'importDraftReconciled');
  assert.equal(audit.actorId, 'reviewer');
});

test('informational listings can be classified without organization or role changes', async t => {
  t.mock.method(config, 'privateReviewEnabled', () => true);
  let update;
  let audit;
  const service = imports({
    company: {
      findFirst: async () => ({ organizationId: uuid }),
      update: async ({ data }) => { update = data; return { id: uuid, revision: 2 }; },
    },
    billingAuditEvent: { create: async ({ data }) => { audit = data; } },
  });
  await service.reconcile(uuid, uuid, 'reviewer', {
    categoryIds: ['CAT-01'], sectorIds: ['SEC-01'], productIds: [], reference: 'Verified company activity',
  });
  assert.deepEqual(update.categories.set, [{ id: 'CAT-01' }]);
  assert.equal(update.organizationId, undefined);
  assert.equal(update.published, undefined);
  assert.equal(update.reviewStatus, undefined);
  assert.equal(audit.action, 'importDraftListingClassified');
  assert.equal(audit.actorId, 'reviewer');
});

test('private tenant operator can classify only their unpublished drafts and cannot submit publication fields', async t => {
  t.mock.method(config, 'privateReviewEnabled', () => true);
  let audit;
  const service = imports({
    company: {
      findFirst: async ({ where }) => {
        assert.equal(where.organizationId, uuid);
        assert.equal(where.published, false);
        return { revision: 1, categories: [], sectors: [], products: [] };
      },
      update: async ({ data }) => {
        assert.equal(data.published, undefined);
        assert.equal(data.organizationId, undefined);
        return { revision: 2 };
      },
    },
    billingAuditEvent: { create: async ({ data }) => { audit = data; } },
  }, { organizationId: uuid });
  const tenant = { organizationId: uuid, userId: 'applier' };
  const input = { categoryIds: ['CAT-02'], sectorIds: [], productIds: [], reference: 'Official company website' };
  await assert.rejects(service.classifyDraft(tenant, uuid, second, { ...input, published: true }), hasCode('INVALID_INPUT'));
  assert.deepEqual(await service.classifyDraft(tenant, uuid, second, input), { changed: true });
  assert.equal(audit.actorId, 'applier');
});
