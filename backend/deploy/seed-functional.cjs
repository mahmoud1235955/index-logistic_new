const { readFileSync } = require('node:fs');
const { createHash } = require('node:crypto');
const { Client } = require('pg');
const { Database } = require('./dist/database');
const { functionalDatabase, runtimeProfile } = require('./dist/config');
const { passwordHash } = require('./dist/identity/security');
const { TradeExplorerImportController } = require('./dist/directory/trade-explorer-import.controller');
const { syntheticCatalogFixtures } = require('./dist/taxonomy/synthetic-catalog-fixtures');

const countries = [
  ['EG', 'Egypt', 'مصر', 'Africa'], ['SA', 'Saudi Arabia', 'السعودية', 'Asia'],
  ['AE', 'United Arab Emirates', 'الإمارات العربية المتحدة', 'Asia'],
  ['DE', 'Germany', 'ألمانيا', 'Europe'], ['US', 'United States', 'الولايات المتحدة', 'North America'],
  ['CN', 'China', 'الصين', 'Asia'],
];
const products = [
  ['alfalfa', 'Alfalfa', 'البرسيم', '121410', 'SEC-01'],
  ['corn', 'Corn', 'الذرة', '100590', 'SEC-01'],
  ['soybean-meal', 'Soybean Meal', 'كسب الصويا', '230400', 'SEC-01'],
  ['grapes', 'Grapes', 'العنب', '080610', 'SEC-01'],
  ['furniture', 'Furniture', 'الأثاث', '940360', 'SEC-08'],
];
const directoryProducts = [
  ['fabric', 'Synthetic test fabric', 'قماش اختباري اصطناعي', '520811', 'SEC-02'],
  ['fertilizer', 'Synthetic test fertilizer', 'سماد اختباري اصطناعي', '310210', 'SEC-03'],
  ['steel', 'Synthetic test steel', 'فولاذ اختباري اصطناعي', '720810', 'SEC-04'],
  ['motor', 'Synthetic test motor', 'محرك اختباري اصطناعي', '850110', 'SEC-05'],
  ['bandages', 'Synthetic test bandages', 'ضمادات اختبارية اصطناعية', '300590', 'SEC-06'],
  ['basket', 'Synthetic test basket', 'سلة اختبارية اصطناعية', '460219', 'SEC-07'],
];
const source = 'Synthetic functional test';
const edition = 'Synthetic functional test';
const date = new Date('2024-01-01Z');
const uuid = key => {
  const hex = createHash('sha256').update('index-functional-v1:' + key).digest('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
};
const actors = ['submitter', 'reviewer', 'supplier', 'importer', 'subscriber'];

async function seed(db, passwords) {
  for (const actor of actors) {
    const staff = actor === 'submitter' || actor === 'reviewer';
    const hash = await passwordHash(passwords[actor]);
    await db.user.upsert({ where: { id: uuid(actor) }, update: {}, create: { id: uuid(actor),
      email: `${actor}@functional.example.test`, name: `${source} ${actor}`, passwordHash: hash,
      emailVerifiedAt: date, directoryReviewer: staff } });
  }
  for (const [code, nameEn, nameAr, region] of countries) {
    await db.country.upsert({ where: { code }, update: {}, create: { code, nameEn, nameAr, region, published: true } });
  }
  for (const [key, nameEn, nameAr, code, sector] of [...products, ...directoryProducts]) {
    const productId = uuid(key);
    await db.product.upsert({ where: { id: productId }, update: {}, create: { id: productId, slug: 'synthetic-' + key,
      nameEn, nameAr, published: true, reviewedAt: date, source, sourceReference: source,
      sectors: { connect: { id: sector } } } });
    for (const [countryCode] of countries) {
      const hsCodeId = uuid(key + countryCode);
      await db.hsCode.upsert({ where: { id: hsCodeId }, update: {}, create: { id: hsCodeId, countryCode, code,
        system: 'HS', edition, nameEn, nameAr, source, sourceReference: source, published: true,
        effectiveFrom: date, classifications: { create: { productId, sourceReference: source, reviewedAt: date, confirmed: true } } } });
    }
  }

  for (const [actor, countryCode, role] of [['supplier', 'US', 'supplier'], ['subscriber', 'US', 'supplier'], ['importer', 'EG', 'importer']]) {
    const organizationId = uuid(actor + '-org');
    const nameEn = `${source} ${actor}`;
    const nameAr = `بيانات اختبار اصطناعية ${actor === 'importer' ? 'مستورد' : 'مورد'} ${actor === 'subscriber' ? 'مشترك' : ''}`.trim();
    await db.organization.upsert({ where: { id: organizationId }, update: {}, create: { id: organizationId, name: nameEn,
      commercialProfile: { create: { role, approvedAt: date } }, memberships: { create: { userId: uuid(actor), role: 'owner' } } } });
    await db.company.upsert({ where: { id: uuid(actor + '-company') }, update: {}, create: { id: uuid(actor + '-company'),
      organizationId, countryCode, nameEn, nameAr, normalizedName: nameEn.toLowerCase(), activityEn: source, activityAr: 'بيانات اختبار اصطناعية',
      reviewStatus: 'verified', reviewedAt: date, reviewedBy: uuid('reviewer'), source, sourceReference: source,
      publicReviewReference: source, published: true } });
    if (actor !== 'importer') {
      await db.company.update({ where: { id: uuid(actor + '-company') }, data: {
        sectors: { connect: { id: 'SEC-01' } },
        categories: { connect: { id: 'CAT-02' } },
        products: { connect: { id: uuid('corn') } },
      } });
    }
    await db.communityConsent.upsert({ where: { userId: uuid(actor) }, update: {}, create: { userId: uuid(actor),
      version: 'm3-local-v1', posting: true, contact: true } });
  }
  const sectorProducts = ['corn', ...directoryProducts.map(([key]) => key), 'furniture'];
  for (let index = 0; index < 31; index++) {
    const key = 'qc03-directory-' + index;
    const organizationId = uuid(key + '-org');
    const sectorIndex = index >= 22 && index <= 28 ? index - 21 : 0;
    const sectorId = 'SEC-0' + (sectorIndex + 1);
    const countryCode = countries[index % countries.length][0];
    const role = index === 20 ? 'importer' : 'supplier';
    const categoryId = index === 1 ? 'CAT-12' : index === 20 ? 'CAT-01' : 'CAT-02';
    const nameEn = `Synthetic directory fixture ${index + 1}`;
    const nameAr = `شركة دليل اختبارية اصطناعية ${index + 1}`;
    await db.organization.upsert({
      where: { id: organizationId }, update: {},
      create: { id: organizationId, name: nameEn, commercialProfile: { create: {
        role, secondaryRole: index === 30 ? 'importer' : undefined, approvedAt: date,
      } } },
    });
    await db.company.upsert({
      where: { id: uuid(key) }, update: {},
      create: {
        id: uuid(key), organizationId, countryCode, nameEn, nameAr, normalizedName: nameEn.toLowerCase(),
        activityEn: index === 1 ? 'Synthetic freight forwarding' : source,
        activityAr: index === 1 ? 'وساطة شحن اختبارية اصطناعية' : 'بيانات اختبار اصطناعية',
        source, sourceReference: source, published: index !== 21,
        ...(index === 21 ? {} : {
          reviewStatus: 'reviewed', reviewedAt: date, reviewedBy: uuid('reviewer'), publicReviewReference: source,
        }),
        sectors: { connect: { id: sectorId } }, categories: { connect: { id: categoryId } },
        products: { connect: { id: uuid(sectorProducts[sectorIndex]) } },
      },
    });
  }
  for (const fixture of syntheticCatalogFixtures) {
    const organizationId = uuid(fixture.key + '-org');
    await db.organization.upsert({ where: { id: organizationId }, update: {}, create: {
      id: organizationId, name: fixture.nameEn,
      ...(fixture.protectedImporter ? { commercialProfile: { create: { role: 'importer', approvedAt: date } } } : {}),
    } });
    await db.company.upsert({ where: { id: uuid(fixture.key) }, update: {}, create: {
      id: uuid(fixture.key), organizationId, countryCode: fixture.countryCode,
      nameEn: fixture.nameEn, nameAr: fixture.nameAr, normalizedName: fixture.nameEn.toLowerCase(),
      activityEn: 'Synthetic catalog navigation', activityAr: 'تنقل اختباري في الكتالوج',
      source, sourceReference: source, published: true,
      reviewStatus: 'reviewed', reviewedAt: date, reviewedBy: uuid('reviewer'), publicReviewReference: source,
      sectors: { connect: { id: fixture.sectorId } },
      categories: { connect: { id: fixture.categoryId } },
    } });
  }

  const importerPost = uuid('importer-post');
  await db.communityPost.upsert({ where: { id: importerPost }, update: {}, create: { id: importerPost,
    organizationId: uuid('importer-org'), authorId: uuid('importer'), countryCode: 'EG', kind: 'question',
    title: 'Synthetic contact request', description: 'Synthetic functional testing only', published: true } });

  const fixtureStart = new Date();
  const futureExpiry = new Date(fixtureStart.getTime() + 30 * 86_400_000);
  for (const [state, published, expiresAt] of [
    ['current', true, futureExpiry], ['expired', true, new Date('2024-02-01Z')], ['withdrawn', false, futureExpiry],
  ]) {
    const id = uuid('qc07-community-' + state);
    await db.communityPost.upsert({ where: { id }, update: {}, create: {
      id, organizationId: uuid('supplier-org'), authorId: uuid('supplier'),
      kind: 'offer', title: 'Synthetic ' + state + ' offer', description: source,
      product: 'Corn', countryCode: 'US', sectorId: 'SEC-01', quantity: '2', unit: 'tonnes',
      published, expiresAt, createdAt: state === 'expired' ? date : fixtureStart,
    } });
  }
  const draftId = uuid('qc07-leopard-freight-draft');
  await db.freightRequest.upsert({ where: { id: draftId }, update: {}, create: {
    id: draftId, ownerId: uuid('importer-org'), status: 'draft', leopardService: 'sea',
    payload: { mode: 'sea', fields: { origin: 'Synthetic origin', destination: 'Synthetic destination',
      cargo: 'Synthetic cartons' }, services: ['pickup'],
      packages: [{ type: 'carton', measure: 'centimetre', mass: 'kilogram',
        count: '2', length: '20', width: '20', height: '20', gross: '10' }] },
  } });

  const plan = await db.subscriptionPlan.findFirstOrThrow({ where: { currency: 'USD', monthlyMinor: 1000 } });
  await db.subscriptionEntitlement.upsert({ where: { id: uuid('synthetic-entitlement') }, update: {},
    create: { id: uuid('synthetic-entitlement'), organizationId: uuid('subscriber-org'), planId: plan.id,
      currency: 'USD', monthlyMinor: 1000, state: 'active', startsAt: date, expiresAt: new Date('2099-01-01Z') } });

  const controller = new TradeExplorerImportController(db, { identifyStaff: async id => {
    if (id !== uuid('submitter') && id !== uuid('reviewer')) throw new Error('Invalid fixture reviewer');
    return { userId: id };
  } });
  const headers = ['type', 'reporterCode', 'direction', 'originCode', 'destinationCode', 'productId', 'hsCodeId',
    'periodStart', 'periodEnd', 'value', 'currency', 'quantity', 'unit', 'source', 'companyId', 'companyRole',
    'observedOn', 'sourceReference', 'postId'];
  async function publish(reference, rows) {
    let batch = await db.tradeExplorerBatch.findFirst({ where: { submittedBy: uuid('submitter'), licenseReference: reference } });
    if (!batch) {
      const buffer = Buffer.from([headers.join(','), ...rows.map(row => headers.map(key => row[key] ?? '').join(','))].join('\n'));
      batch = await controller.stage(uuid('submitter'), { originalname: 'synthetic.csv', buffer }, '{}', reference);
    }
    if (batch.state === 'pending') await controller.review(uuid('reviewer'), batch.id, { action: 'approve', licensed: true });
  }
  const statistics = [];
  for (const [partner] of countries.slice(1)) {
    for (const [key] of products) {
      for (const [originCode, destinationCode] of [[partner, 'EG'], ['EG', partner]]) {
        for (const direction of ['import', 'export']) {
          const reporterCode = direction === 'import' ? destinationCode : originCode;
          for (const year of [2024, 2025]) {
            statistics.push({ type: 'national', reporterCode, direction, originCode, destinationCode, productId: uuid(key),
              hsCodeId: uuid(key + reporterCode), periodStart: year + '-01-01', periodEnd: year + '-12-31',
              value: '1200', currency: 'USD', quantity: '100', unit: 'kg', source });
          }
        }
      }
    }
  }
  await publish('Synthetic national trade fixture v1', statistics);
  await publish('Synthetic company trade fixture v1', ['supplier', 'importer'].map(companyRole => ({
    type: 'company', originCode: 'US', destinationCode: 'EG', productId: uuid('corn'), hsCodeId: uuid('cornEG'),
    companyId: uuid(companyRole + '-company'), companyRole, observedOn: '2024-06-15', source,
    sourceReference: source, postId: companyRole === 'importer' ? importerPost : undefined,
  })));
}

async function main() {
  const databaseUrl = readFileSync('/run/secrets/migration_database_url', 'utf8').trim();
  const url = new URL(databaseUrl);
  if (runtimeProfile() !== 'functional' || process.env.NODE_ENV !== 'test' ||
      process.env.INDEX_FUNCTIONAL_TEST !== '1' || url.protocol !== 'postgresql:' || url.hostname !== 'db' ||
      url.pathname !== '/' + functionalDatabase || url.username !== 'index_functional_owner' || url.search || url.hash) {
    throw new Error('Fixture runner requires the isolated functional test database');
  }
  const passwords = JSON.parse(readFileSync('/run/secrets/fixture_password', 'utf8'));
  if (!actors.every(actor => /^[0-9a-f]{48}$/.test(passwords[actor] ?? '')) ||
      new Set(actors.map(actor => passwords[actor])).size !== actors.length) throw new Error('Fixture passwords unavailable');
  const lock = new Client({ connectionString: databaseUrl });
  const db = new Database({ databaseUrl });
  await lock.connect();
  try {
    await lock.query('SELECT pg_advisory_lock(27849911)');
    await seed(db, passwords);
    console.log('Synthetic functional fixtures ready');
  } finally {
    await Promise.all([db.$disconnect(), lock.end()]);
  }
}

main().catch(error => {
  console.error('Functional fixture setup failed:', error.code ?? error.getResponse?.().errorCode ?? error.name);
  process.exitCode = 1;
});
