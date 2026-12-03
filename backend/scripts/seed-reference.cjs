const { Client } = require('pg');

// Assigned ISO 3166-1 alpha-2 codes. See https://www.iso.org/iso-3166-country-codes.html
// Names are localized territory display names from Node's ICU/Unicode CLDR data.
const codes = `
AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ
BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ
DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR
GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY
HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT
JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ
LA LB LC LI LK LR LS LT LU LV LY
MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ
NA NC NE NF NG NI NL NO NP NR NU NZ OM
PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW
SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ
TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ
UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW
`.trim().split(/\s+/);

function countryNames() {
  if (codes.length !== 249 || new Set(codes).size !== 249) {
    throw new Error('Expected 249 distinct ISO alpha-2 codes');
  }
  const labels = ['ar', 'en'].map(locale =>
    new Intl.DisplayNames(locale, { type: 'region', fallback: 'none' }));
  if (labels[0].resolvedOptions().locale !== 'ar') {
    throw new Error('Node must have Arabic ICU locale data');
  }
  return codes.map(code => {
    const [nameAr, nameEn] = labels.map(label => label.of(code));
    if (!nameAr || !nameEn || !/\p{Script=Arabic}/u.test(nameAr)) {
      throw new Error(`Missing localized names for ${code}`);
    }
    return { code, nameAr, nameEn };
  });
}

function verifyTaxonomy(rows, prefix, count) {
  const expected = Array.from({ length: count }, (_, index) =>
    `${prefix}-${String(index + 1).padStart(2, '0')}`);
  const ids = new Set(rows.map(row => row.id));
  const missing = expected.filter(id => !ids.has(id));
  if (missing.length || ids.size !== count) {
    throw new Error(`Expected exactly ${count} ${prefix} IDs, found ${ids.size}; missing: ${missing.join(', ') || 'none'}`);
  }
}

async function main() {
  const url = URL.parse(process.env.DATABASE_URL ?? '');
  if (process.env.NODE_ENV === 'production' || !url ||
      !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1', '[::1]'].includes(url.hostname) ||
      url.searchParams.has('host') || url.searchParams.has('hostaddr')) {
    throw new Error('Reference seeding requires a local, non-production PostgreSQL database');
  }
  const countries = countryNames();
  const db = new Client({ connectionString: url.toString() });
  await db.connect();
  try {
    await db.query('BEGIN');
    const sectors = await db.query('SELECT id FROM "Sector"');
    const categories = await db.query('SELECT id FROM service_categories');
    verifyTaxonomy(sectors.rows, 'SEC', 8);
    verifyTaxonomy(categories.rows, 'CAT', 35);

    const inserted = await db.query(`
      INSERT INTO "Country" (code, "nameAr", "nameEn", published)
      SELECT code, "nameAr", "nameEn", false
      FROM jsonb_to_recordset($1::jsonb) AS entry(code text, "nameAr" text, "nameEn" text)
      ON CONFLICT (code) DO NOTHING
    `, [JSON.stringify(countries)]);
    const { rows: [counts] } = await db.query(`
      SELECT count(*)::int AS total,
             count(*) FILTER (WHERE code = ANY($1::text[]))::int AS "isoCountries",
             count(*) FILTER (WHERE published)::int AS published
      FROM "Country"
    `, [codes]);
    await db.query('COMMIT');
    console.log({ countries: counts, inserted: inserted.rowCount,
      preserved: counts.total - inserted.rowCount, sectors: sectors.rowCount,
      serviceCategories: categories.rowCount, cldr: process.versions.cldr });
  } catch (error) {
    await db.query('ROLLBACK');
    throw error;
  } finally {
    await db.end();
  }
}

main().catch(error => {
  console.error(`Reference seed failed: ${error.message}`);
  process.exitCode = 1;
});
