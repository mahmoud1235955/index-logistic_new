const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { Client } = require('pg');
const { SearchService } = require('../dist/search/search.module');
const { Prisma } = require('../dist/generated/prisma/client');

test('company HS search binds exact leading-zero codes with the requested filters', async () => {
  const queries = [];
  const search = new SearchService({ $queryRaw: async (strings, ...values) => {
    queries.push(Prisma.sql(strings, ...values));
    return [];
  } });
  for (const q of ['010203', '٠١.٠٢.٠٣', '۰۱-۰۲-۰۳']) {
    await search.find({ type: 'company', q, country: 'EG', sector: 'SEC-01', category: 'CAT-02',
      activity: 'Freight', limit: '1' });
  }
  for (const query of queries) {
    assert.ok(query.values.includes('010203'));
    for (const value of ['EG', 'SEC-01', 'CAT-02', 'Freight']) assert.ok(query.values.includes(value));
    assert.match(query.text, /"_CompanyToProduct"/);
    assert.match(query.text, /"ProductHsClassification"/);
    assert.match(query.text, /"secondaryRole" = 'importer'/);
    assert.match(query.text, /link\.confirmed AND hs\.code = \$\d+/);
  }
});

test('search rejects excess concurrent queries and releases capacity after errors', async () => {
  const pending = [];
  const search = new SearchService({
    $queryRaw: () => new Promise((resolve, reject) => pending.push({ resolve, reject })),
  });
  const first = Array.from({ length: 6 }, () => search.find({ type: 'company', q: 'transport' }));
  await assert.rejects(search.find({ q: 'not queued' }), error => error.getStatus() === 429);
  pending[0].reject(new Error('database unavailable'));
  await assert.rejects(first[0], /database unavailable/);
  const resumed = search.find({ q: 'resumed' });
  assert.equal(pending.length, 7);
  for (const request of pending.slice(1)) request.resolve([]);
  await Promise.all([...first.slice(1), resumed]);
});

test('ranked bilingual search, filter isolation and a selective indexed plan', async () => {
  const db = new Client({ connectionString: process.env.DATABASE_URL });
  await db.connect();
  try {
    await db.query('BEGIN');
    const organization = randomUUID();
    const reviewedBy = randomUUID();
    await db.query('INSERT INTO "Organization" (id,name) VALUES ($1,$2)', [organization, 'Isolated B5 fixture']);
    await db.query(`INSERT INTO "Country" (code,"nameAr","nameEn",published)
      VALUES ('XQ','اختبار ألف','Test A',true),('XW','اختبار باء','Test B',false)`);
    const batch = randomUUID();
    await db.query(`INSERT INTO "ImportBatch"
      (id,"organizationId","idempotencyKey","requestHash","contentHash","fileName","fileSize",source,
       "sourceReference",license,"allowPublication",status,"createdBy","rowCount","createdCount",headers)
      VALUES ($1,$2,$3,repeat('a',64),repeat('b',64),'test.csv',1,'Fixture','Private','Fixture',true,'applied',$4,1,1,ARRAY['fixture'])`,
      [batch, organization, randomUUID(), reviewedBy]);

    async function addCompany(ar, en, { published = true, country = 'XQ', verification = 'reviewed', importBatch = null } = {}) {
      const id = randomUUID();
      await db.query(`INSERT INTO "Company"
        (id,"organizationId","countryCode","nameAr","nameEn","normalizedName","activityAr","activityEn",
         source,"sourceReference","reviewStatus","reviewedAt","reviewedBy","publicReviewReference",published,
         "contactEmail","importBatchId","importRowNumber")
        VALUES ($1,$2,$3,$4,$5::text,lower($5::text),'تخزين مبرد','Cold storage','Fixture','neverindexreference',
          $6,'2025-01-01',$7,'Fixture',$8,'neverindexcontact@example.test',$9,$10)`,
        [id, organization, country, ar, en, verification, reviewedBy, published, importBatch, importBatch ? 2 : null]);
      return id;
    }
    const exact = await addCompany('شركة إمداد', 'Synthetic Logistics');
    const alternate = await addCompany('شركة أخرى', 'Synthetic Logistics Branch', { verification: 'verified' });
    const draft = await addCompany('شركة مسودة', 'Synthetic Logistics Draft', { published: false });
    const hiddenCountry = await addCompany('شركة خاصة', 'Synthetic Logistics Hidden Country', { country: 'XW' });
    const unapprovedImport = await addCompany('شركة استيراد', 'Synthetic Logistics Pending Batch', { importBatch: batch });
    const suspended = await addCompany('شركة موقوفة', 'Synthetic Logistics Suspended', { verification: 'verified' });
    await db.query('UPDATE "Company" SET "suspendedAt"=now() WHERE id=$1', [suspended]);
    await db.query('INSERT INTO "_CompanyToSector" ("A","B") VALUES ($1,$2)', [exact, 'SEC-02']);
    await db.query('INSERT INTO "_CompanyToServiceCategory" ("A","B") VALUES ($1,$2)', [exact, 'CAT-03']);

    const product = randomUUID();
    const hiddenProduct = randomUUID();
    const hs = randomUUID();
    const hiddenHs = randomUUID();
    await db.query(`INSERT INTO "Product" (id,slug,"nameAr","nameEn",aliases,published,source,"sourceReference")
      VALUES ($1,'fixture-item','بضاعة تجريبية','Shipment fixtures',ARRAY['logistics apparatus','sentineltrigram','إدارة الشؤون مسؤوليّة البيئة'],true,'Fixture','Private'),
      ($2,'fixture-hidden','منتج خاص','Unpublished fixtures',ARRAY['secretalias'],false,'Fixture','Private')`, [product, hiddenProduct]);
    await db.query('INSERT INTO "_ProductToSector" ("A","B") VALUES ($1,$2)', [product, 'SEC-02']);
    await db.query('INSERT INTO "_CompanyToProduct" ("A","B") VALUES ($1,$2),($1,$3)', [exact, product, hiddenProduct]);
    await db.query(`INSERT INTO "HsCode"
      (id,system,edition,"countryCode",code,"nameAr","nameEn","effectiveFrom",source,"sourceReference",published)
      VALUES ($1,'FIXTURE','1','XQ','010203','رمز تجريبي','Fixture code','2025-01-01','Fixture','Private',true),
      ($2,'FIXTURE','1','XW','999999','رمز خاص','Hidden country code','2025-01-01','Fixture','Private',true)`, [hs, hiddenHs]);
    await db.query(`INSERT INTO "ProductHsClassification" ("productId","hsCodeId","sourceReference","reviewedAt",confirmed)
      VALUES ($1,$2,'Private','2025-01-01',true)`, [product, hs]);
    const fuzzyHs = randomUUID();
    await db.query(`INSERT INTO "HsCode"
      (id,system,edition,"countryCode",code,"nameAr","nameEn","effectiveFrom",source,"sourceReference",published)
      VALUES ($1,'FIXTURE','1','XQ','010204','رمز مشابه','01.02.03','2025-01-01','Fixture','Private',true)`, [fuzzyHs]);

    let lastSql;
    const search = new SearchService({
      async $queryRaw(strings, ...values) {
        lastSql = Prisma.sql(strings, ...values);
        return (await db.query(lastSql.text, lastSql.values)).rows;
      },
    });
    const ids = data => data.map(item => item.id);
    const companyPage = await search.find({ type: 'company', q: 'synthetic logistics', limit: '1' });
    assert.deepEqual(ids(companyPage.data), [exact]);
    assert.ok(companyPage.nextCursor);
    const next = await search.find({ type: 'company', q: 'synthetic logistics', after: companyPage.nextCursor, limit: '1' });
    assert.deepEqual(ids(next.data), [alternate]);
    assert.equal(next.nextCursor, null);
    const ties = [];
    let after;
    do {
      const tied = await search.find({ type: 'company', country: 'XQ', limit: '1', after });
      ties.push(...ids(tied.data));
      after = tied.nextCursor ?? undefined;
      assert.ok(ties.length <= 2, 'cursor repeated records');
    } while (after);
    assert.deepEqual(ties, [exact, alternate].sort());
    await assert.rejects(search.find({ type: 'product', q: 'synthetic logistics', after: companyPage.nextCursor }),
      error => error.getStatus() === 400);
    for (const invalid of [
      { q: 'x'.repeat(121) }, { q: 'bad\u0000value' }, { limit: '0' }, { limit: '51' }, { after: 'invalid' },
    ]) {
      await assert.rejects(search.find(invalid), error => error.getStatus() === 400);
    }
    assert.deepEqual(ids((await search.find({
      type: 'company', q: 'شَرِكَة إمداد', country: 'XQ', sector: 'SEC-02',
      activity: 'تَخْزِين', verification: 'reviewed', category: 'CAT-03',
    })).data), [exact]);
    for (const q of ['شركة إمداد', 'شَرِكَة أمداد', 'شركه آمداد', 'شركة ٱمداد', 'ش‍ركة امداد', 'شركة synthetic logistics']) {
      assert.deepEqual(ids((await search.find({ type: 'company', q, country: 'XQ', sector: 'SEC-02' })).data), [exact]);
    }
    for (const q of ['إداره الشوون', 'مسؤولية البيئة', 'مسئوليه البيئه', 'بضاعة shipments']) {
      assert.deepEqual(ids((await search.find({ type: 'product', q })).data), [product]);
    }
    assert.deepEqual(ids((await search.find({ type: 'company', q: 'synthetic logistics', verification: 'verified' })).data), [alternate]);
    assert.deepEqual(ids((await search.find({ type: 'company', q: 'sentineltrigram' })).data), [exact]);
    assert.equal((await search.find({ q: 'neverindexcontact' })).data.length, 0);
    assert.equal((await search.find({ q: 'neverindexreference' })).data.length, 0);
    assert.equal((await search.find({ q: 'secretalias' })).data.length, 0);
    const published = await search.find({ q: 'synthetic logistics' });
    assert.ok(!published.data.some(item => [draft, hiddenCountry, unapprovedImport, suspended, hiddenProduct, hiddenHs].includes(item.id)));
    assert.ok(published.data.every(item => !('contactEmail' in item) && !('sourceReference' in item) && !('organizationId' in item)));
    assert.deepEqual(ids((await search.find({ type: 'product', q: 'shipments' })).data), [product]);
    assert.deepEqual(ids((await search.find({ type: 'product', q: 'logistcs' })).data), [product]);
    assert.deepEqual(ids((await search.find({ type: 'product', q: '٠١٠٢٠٣', country: 'XQ', sector: 'SEC-02' })).data), [product]);
    const hsResults = await search.find({ type: 'hsCode', q: '٠١٠٢٠٣', country: 'XQ', sector: 'SEC-02' });
    assert.equal(hsResults.data[0].code, '010203');
    assert.deepEqual(ids(hsResults.data), [hs]);
    for (const q of ['010203', '0102.03', '01.02.03', '01 02 03', '01-02-03', '۰۱٫۰۲٫۰۳', '０１０２０３']) {
      const codePage = await search.find({ q, country: 'XQ', limit: '1' });
      assert.equal(codePage.data[0].id, hs);
      assert.equal(codePage.data[0].code, '010203');
      assert.ok(codePage.data[0].rank >= 25000);
      assert.ok(codePage.nextCursor);
      const rest = await search.find({ q, country: 'XQ', after: codePage.nextCursor });
      assert.ok(!rest.data.some(hit => hit.id === hs));
      assert.ok(rest.data.some(hit => hit.id === product));
    }
    const fuzzyHsResults = await search.find({ type: 'hsCode', q: '01.02.03', country: 'XQ' });
    assert.ok(fuzzyHsResults.data.some(hit => hit.id === fuzzyHs));
    assert.equal(fuzzyHsResults.data[0].id, hs);
    assert.deepEqual(await search.find({ type: 'company', q: 'Synthetic Logistics', country: 'XW' }), { data: [], nextCursor: null });
    assert.deepEqual(await search.find({ type: 'company', q: "x%' OR 1=1 --" }), { data: [], nextCursor: null });
    assert.equal((await search.find({ type: 'hsCode', q: '999999' })).data.length, 0);
    assert.equal((await search.find({ type: 'category', sector: 'SEC-02' })).data.length, 0);
    assert.equal((await search.find({ type: 'category', q: 'CAT-03' })).data[0].id, 'CAT-03');

    const size = Number(process.env.B5_BENCH_ROWS ?? 12000);
    assert.ok([12000, 100000].includes(size));
    await db.query(`INSERT INTO "Product" (id,slug,"nameAr","nameEn",published,source,"sourceReference")
      SELECT gen_random_uuid(), 'b5-perf-' || g, 'اختبار', 'Synthetic ' || md5(g::text), true, 'Fixture', 'Private'
      FROM generate_series(1, $1::int) g`, [size]);
    await db.query("SELECT gin_clean_pending_list('b5_product_fts'), gin_clean_pending_list('b5_product_trgm')");
    await db.query('ANALYZE "Product"');
    assert.deepEqual(ids((await search.find({ type: 'product', q: 'sentineltrigram' })).data), [product]);
    const times = [];
    const plans = new Set();
    const describe = plan => [plan['Node Type'] + (plan['Index Name'] ? ` [${plan['Index Name']}]` : ''),
      ...(plan.Plans ?? []).flatMap(describe)];
    for (let sample = 0; sample < 21; sample++) {
      const result = await db.query('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' + lastSql.text, lastSql.values);
      const [{ Plan, 'Execution Time': milliseconds }] = result.rows[0]['QUERY PLAN'];
      const plan = describe(Plan).join(' > ');
      assert.match(plan, /b5_product_fts/);
      assert.match(plan, /b5_product_trgm/);
      plans.add(plan);
      if (sample) times.push(milliseconds);
    }
    times.sort((a, b) => a - b);
    const percentile = n => times[Math.ceil(times.length * n) - 1];
    assert.ok(percentile(.95) < 1000, `Selective search p95 was ${percentile(.95)} ms`);
    console.log(`B5 ${size} isolated products, ${times.length} warm serial samples, server p50 ${percentile(.50)} ms, p95 ${percentile(.95)} ms`);
    for (const plan of plans) console.log(`B5 plan: ${plan}`);
  } finally {
    try { await db.query('ROLLBACK'); }
    finally { await db.end(); }
  }
});
