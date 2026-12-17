const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { Module } = require('@nestjs/common');
const { NestFactory } = require('@nestjs/core');
const { Database } = require('../dist/database');
const { digest } = require('../dist/identity/security');
const { ownerPublication } = require('../dist/imports/startup-publication');
const { PublicDirectoryController } = require('../dist/directory/public-directory.controller');
const { SearchService, SearchModule } = require('../dist/search/search.module');
const { DatabaseModule } = require('../dist/database');
const { environment } = require('../dist/config');

const hasCode = code => error => error.getResponse?.().errorCode === code;

test('public exporter and service projections are isolated from purchasing identities; products publish and withdraw alone', {
  skip: process.env.INDEX_OWNER_INTEGRATION !== '1',
}, async () => {
  const databaseUrl = process.env.DATABASE_URL;
  const target = new URL(databaseUrl);
  assert.equal(target.hostname, '127.0.0.1');
  assert.equal(target.pathname, '/index_owner_publication_test');
  const db = new Database({ databaseUrl });
  const search = new SearchService(db);
  let app;
  try {
    const owner = await db.user.create({ data: { email: 'owner-v2@example.test', name: 'Synthetic owner',
      passwordHash: 'only-for-fixture', emailVerifiedAt: new Date(),
      staffFactor: { create: { encryptedSecret: Buffer.from('fixture'), enabledAt: new Date(), pendingUntil: new Date() } } } });
    const ownerToken = async (userId = owner.id) => {
      const value = randomUUID().replaceAll('-', '') + 'a'.repeat(11);
      await db.session.create({ data: { userId, accessHash: digest(value),
        accessExpiresAt: new Date(Date.now() + 300_000), expiresAt: new Date(Date.now() + 600_000), staffMfaAt: new Date() } });
      return value;
    };
    const outsider = await db.user.create({ data: { email: 'outsider-v2@example.test', name: 'Synthetic outsider',
      passwordHash: 'only-for-fixture', emailVerifiedAt: new Date() } });
    const rightsEvidence = 'Synthetic rights clearance for an isolated fixture.';
    const rights = { source: 'https://example.test/evidence', evidenceHash: digest(rightsEvidence), evidence: rightsEvidence,
      basis: 'independentlyDocumentedFacts', decisionReference: 'Synthetic evidence only' };

    class PublicApiFixture {}
    Module({ imports: [SearchModule], controllers: [PublicDirectoryController],
      providers: [{ provide: Database, useValue: db }] })(PublicApiFixture);
    // Reuse the normal search controller with the same isolated database.
    const fixtureEnv = { databaseUrl, bindHost: '127.0.0.1', port: 0, development: false };
    const providers = Reflect.getMetadata('providers', DatabaseModule);
    const parameter = providers.find(entry => entry.provide === environment);
    const original = parameter.useFactory;
    parameter.useFactory = () => fixtureEnv;
    try {
      app = await NestFactory.create(PublicApiFixture, { logger: false });
      app.setGlobalPrefix('api/v1');
      await app.listen(0, '127.0.0.1');
    } finally {
      parameter.useFactory = original;
    }
    const get = (route, bearer) => fetch((app.getHttpServer().address().port ?
      'http://127.0.0.1:' + app.getHttpServer().address().port : '') + '/api/v1/' + route,
      bearer ? { headers: { authorization: 'Bearer ' + bearer } } : undefined);
    const data = async (route, bearer) => {
      const response = await get(route, bearer);
      assert.equal(response.status, 200);
      return (await response.json()).data;
    };

    const labelOnly = { version: 2, profiles: [], countries: [],
      products: [{ slug: 'soybean-meal', nameEn: 'Soybean meal', nameAr: 'كسب فول الصويا', rights }] };
    const labelToken = await ownerToken();
    const labelPreview = await ownerPublication(db, owner.id, { action: 'preview', accessToken: labelToken, manifest: labelOnly });
    assert.equal((await data('directory/products?q=soybean')).length, 0);
    const label = await ownerPublication(db, owner.id, { action: 'publish', accessToken: labelToken,
      manifest: labelOnly, approvalHash: labelPreview.approvalHash });
    assert.equal(label.profilesPublished, 0);
    assert.equal(label.productsPublished, 1);
    const foundLabel = (await data('directory/products?q=soybean'))[0];
    assert.deepEqual(foundLabel.hsClassifications, []);

    await db.country.create({ data: { code: 'XJ', nameEn: 'Synthetic country V2', nameAr: 'Synthetic country V2', published: true } });
    await db.serviceCategory.updateMany({ where: { id: { in: ['CAT-02', 'CAT-12'] } }, data: { published: true } });
    const legalName = 'Synthetic public manufacturer';
    const protectedIds = [];
    for (const [primary, secondary, suffix] of [['supplier', 'importer', 'dual'], ['importer', null, 'primary']]) {
      const org = await db.organization.create({ data: { name: 'Private counterparty ' + suffix,
        commercialProfile: { create: { role: primary, secondaryRole: secondary, approvedAt: new Date() } } } });
      const company = await db.company.create({ data: {
        organizationId: org.id, countryCode: 'XJ', nameAr: 'Private buying identity ' + suffix,
        nameEn: suffix === 'dual' ? legalName : 'Private buying identity ' + suffix,
        normalizedName: suffix === 'dual' ? legalName.toLowerCase() : suffix, activityAr: 'purchasecanaryv2',
        activityEn: 'purchasecanaryv2', source: 'Fixture', sourceReference: 'privatecounterpartycanary',
        published: true, reviewedBy: owner.id, reviewedAt: new Date(), reviewStatus: 'reviewed',
        publicReviewReference: 'Fixture only', website: 'https://private.example.test', contactEmail: 'private@example.test',
        products: { connect: { id: foundLabel.id } },
      } });
      protectedIds.push(company.id);
    }

    const fields = { countryCode: 'XJ', website: 'https://public.example.test', identityEvidence: 'https://example.test/identity',
      privacy: 'publicBusinessFactsOnly', rights };
    const manufacturer = { ...fields, kind: 'exporterManufacturer', nameAr: 'Synthetic public manufacturer',
      nameEn: legalName, activityAr: 'Public export activity', activityEn: 'Public export activity',
      sectorIds: ['SEC-01'], products: [{ slug: 'soybean-meal', rights }] };
    const service = { ...fields, kind: 'serviceProvider', nameAr: 'Synthetic forwarding provider',
      nameEn: 'Synthetic forwarding provider', activityAr: 'Public freight forwarding', activityEn: 'Public freight forwarding',
      categoryIds: ['CAT-12'] };
    const accessToken = await ownerToken();
    const commands = manifest => ({ action: 'preview', accessToken, manifest });
    const manifest = { version: 2, profiles: [manufacturer, service], countries: [], products: [] };
    await assert.rejects(ownerPublication(db, owner.id, { ...commands(manifest), accessToken: await ownerToken(outsider.id) }),
      hasCode('FRESH_OWNER_MFA_REQUIRED'));
    for (const extra of [
      { companyId: protectedIds[0] }, { activityEn: 'Email private@example.test' },
      { privacy: 'publicAndProtected' }, { counterparties: [{ name: 'privatecounterpartycanary' }] },
    ]) {
      await assert.rejects(ownerPublication(db, owner.id, commands({ ...manifest, profiles: [{ ...manufacturer, ...extra }] })),
        error => error.getStatus() === 400);
    }
    await assert.rejects(ownerPublication(db, owner.id, commands({ ...manifest, profiles: [{ ...service, categoryIds: ['CAT-01'] }] })),
      error => error.getStatus() === 400);

    const { approvalHash } = await ownerPublication(db, owner.id, commands(manifest));
    assert.equal((await data('directory/companies?country=XJ')).length, 0);
    await assert.rejects(ownerPublication(db, owner.id, { action: 'publish', accessToken, approvalHash,
      manifest: { ...manifest, profiles: [{ ...manufacturer, activityEn: 'Changed public content' }, service] } }),
    hasCode('OWNER_APPROVAL_PAYLOAD_CHANGED'));
    const publication = await ownerPublication(db, owner.id, { action: 'publish', accessToken, manifest, approvalHash });
    assert.equal(publication.profilesPublished, 2);
    for (const token of [undefined, await ownerToken(outsider.id)]) {
      const profiles = await data('directory/companies?country=XJ', token);
      assert.equal(profiles.length, 2);
      assert.ok(profiles.every(profile => !protectedIds.includes(profile.id)));
      for (const id of protectedIds) assert.equal((await get('directory/companies/' + id, token)).status, 404);
      const manufacturerResult = profiles.find(profile => profile.nameEn === legalName);
      const detail = await get('directory/companies/' + manufacturerResult.id, token);
      assert.equal(detail.status, 200);
      const body = await detail.json();
      assert.equal(body.website, fields.website);
      assert.deepEqual(body.branches, []);
      assert.ok(!/purchasecanaryv2|privatecounterpartycanary|private@example|private\.example|organizationId|contactEmail|contactPhone/.test(JSON.stringify(body)));
      assert.deepEqual((await data('directory/companies?country=XJ&category=CAT-02&sector=SEC-01&product=' + foundLabel.id, token))
        .map(profile => profile.id), [manufacturerResult.id]);
      assert.deepEqual((await data('search?type=company&country=XJ&category=CAT-02&sector=SEC-01&q=Soybean', token))
        .map(profile => profile.id), [manufacturerResult.id]);
      assert.equal((await data('search?type=all&q=purchasecanaryv2', token)).length, 0);
      assert.equal((await data('search?type=all&q=privatecounterpartycanary', token)).length, 0);
      assert.equal((await data('directory/companies?country=XJ&category=CAT-12&sector=SEC-01', token)).length, 0);
      const first = await get('directory/companies?country=XJ&limit=1', token).then(response => response.json());
      const second = await data('directory/companies?country=XJ&limit=1&after=' + first.nextCursor, token);
      assert.notEqual(first.data[0].id, second[0].id);
    }
    assert.equal((await get('directory/import-review')).status, 404);
    await assert.rejects(ownerPublication(db, owner.id, commands(manifest)), hasCode('OWNER_PUBLIC_PROFILE_EXISTS'));
    await ownerPublication(db, owner.id, { action: 'withdraw', accessToken: await ownerToken(),
      approvalId: label.approvalId, reason: 'Synthetic label-only takedown' });
    assert.equal((await data('directory/products?q=soybean')).length, 0);
    assert.equal((await data('directory/companies?country=XJ&product=' + foundLabel.id)).length, 0);
    assert.equal((await data('search?type=company&country=XJ&q=Soybean')).length, 0);

    await ownerPublication(db, owner.id, { action: 'withdraw', accessToken: await ownerToken(),
      approvalId: publication.approvalId, reason: 'Synthetic profile takedown' });
    assert.equal((await data('directory/companies?country=XJ')).length, 0);
    assert.equal((await search.find({ type: 'company', q: 'Synthetic public manufacturer', country: 'XJ' })).data.length, 0);
    assert.equal(await db.publicBusinessProfile.count({ where: { approvalId: publication.approvalId, suspendedAt: { not: null } } }), 2);
    assert.equal(await db.company.count({ where: { id: { in: protectedIds }, published: true } }), 2);
    assert.equal(await db.billingAuditEvent.count({ where: { subject: publication.approvalId } }), 2);
  } finally {
    if (app) await app.close();
    await db.$disconnect();
  }
});
