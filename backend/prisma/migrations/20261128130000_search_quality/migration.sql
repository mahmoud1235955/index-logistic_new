ALTER TABLE "Company" ADD COLUMN "suspendedAt" TIMESTAMP(3);

-- Replace the normalization function and rebuild every dependent expression index.
CREATE OR REPLACE FUNCTION b5_normalize(input text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE RETURN
  btrim(regexp_replace(
    translate(
      regexp_replace(
        lower(regexp_replace(normalize(input, NFKC),
          U&'[\0610-\061A\0640\064B-\065F\0670\06D6-\06ED\200B-\200F\202A-\202E\2060-\206F]', '', 'g')),
        'مس[ؤئوي]ول', 'مسوول', 'g'),
      'أإآٱىیکؤئة٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹ء', 'ااااييكويه01234567890123456789'),
    '[^[:alnum:]]+', ' ', 'g'));

REINDEX INDEX b5_company_fts;
REINDEX INDEX b5_company_trgm;
REINDEX INDEX b5_company_activity;
REINDEX INDEX b5_product_fts;
REINDEX INDEX b5_product_trgm;
REINDEX INDEX b5_hs_fts;
REINDEX INDEX b5_hs_trgm;
REINDEX INDEX b5_category_fts;
REINDEX INDEX b5_category_trgm;

CREATE OR REPLACE VIEW b5_company_search AS
  SELECT c.id, c."nameAr", c."nameEn", c."countryCode", c."reviewStatus",
    b5_normalize(c."activityAr" || ' ' || c."activityEn") AS activity,
    b5_normalize(c."nameAr" || ' ' || c."nameEn" || ' ' || c."activityAr" || ' ' || c."activityEn") AS search_text,
    b5_vector(c."nameAr" || ' ' || c."nameEn" || ' ' || c."activityAr" || ' ' || c."activityEn") AS search_vector
  FROM "Company" c
  JOIN "Country" country ON country.code = c."countryCode" AND country.published
  LEFT JOIN "ImportBatch" b ON b.id = c."importBatchId"
  WHERE c.published AND c."suspendedAt" IS NULL AND c."reviewStatus" IN ('reviewed', 'verified')
    AND (c."importBatchId" IS NULL OR (b.status = 'approved' AND b."allowPublication"));
