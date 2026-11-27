CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE FUNCTION b5_normalize(input text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE RETURN
  btrim(regexp_replace(
    translate(lower(regexp_replace(normalize(input, NFKC), '[ـً-ٰٟ]', '', 'g')),
      'أإآٱىیک٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', 'ااااييك01234567890123456789'),
    '[^[:alnum:]]+', ' ', 'g'));

CREATE FUNCTION b5_vector(input text) RETURNS tsvector
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE RETURN
  to_tsvector('pg_catalog.english'::regconfig, b5_normalize(input));

CREATE FUNCTION b5_product_text(ar text, en text, aliases text[]) RETURNS text
LANGUAGE sql IMMUTABLE PARALLEL SAFE RETURN ar || ' ' || en || ' ' || array_to_string(aliases, ' ');

CREATE INDEX b5_company_fts ON "Company" USING gin
  (b5_vector("nameAr" || ' ' || "nameEn" || ' ' || "activityAr" || ' ' || "activityEn")) WHERE published;
CREATE INDEX b5_company_trgm ON "Company" USING gin
  (b5_normalize("nameAr" || ' ' || "nameEn" || ' ' || "activityAr" || ' ' || "activityEn") gin_trgm_ops) WHERE published;
CREATE INDEX b5_company_activity ON "Company" USING gin
  (b5_normalize("activityAr" || ' ' || "activityEn") gin_trgm_ops) WHERE published;
CREATE INDEX b5_company_filters ON "Company" ("countryCode", "reviewStatus", id) WHERE published;

CREATE INDEX b5_product_fts ON "Product" USING gin
  (b5_vector(b5_product_text("nameAr", "nameEn", aliases))) WHERE published;
CREATE INDEX b5_product_trgm ON "Product" USING gin
  (b5_normalize(b5_product_text("nameAr", "nameEn", aliases)) gin_trgm_ops) WHERE published;

CREATE INDEX b5_hs_fts ON "HsCode" USING gin
  (b5_vector(code || ' ' || "nameAr" || ' ' || "nameEn" || ' ' || system || ' ' || edition)) WHERE published;
CREATE INDEX b5_hs_trgm ON "HsCode" USING gin
  (b5_normalize(code || ' ' || "nameAr" || ' ' || "nameEn" || ' ' || system || ' ' || edition) gin_trgm_ops) WHERE published;
CREATE INDEX b5_hs_exact ON "HsCode" (code, "countryCode") WHERE published;

CREATE INDEX b5_category_fts ON service_categories USING gin
  (b5_vector(id || ' ' || name_ar || ' ' || name_en || ' ' || coalesce(description_ar, '') || ' ' || coalesce(description_en, '')))
  WHERE published;
CREATE INDEX b5_category_trgm ON service_categories USING gin
  (b5_normalize(id || ' ' || name_ar || ' ' || name_en || ' ' || coalesce(description_ar, '') || ' ' || coalesce(description_en, '')) gin_trgm_ops)
  WHERE published;

CREATE VIEW b5_company_search AS
  SELECT c.id, c."nameAr", c."nameEn", c."countryCode", c."reviewStatus",
    b5_normalize(c."activityAr" || ' ' || c."activityEn") AS activity,
    b5_normalize(c."nameAr" || ' ' || c."nameEn" || ' ' || c."activityAr" || ' ' || c."activityEn") AS search_text,
    b5_vector(c."nameAr" || ' ' || c."nameEn" || ' ' || c."activityAr" || ' ' || c."activityEn") AS search_vector
  FROM "Company" c
  JOIN "Country" country ON country.code = c."countryCode" AND country.published
  LEFT JOIN "ImportBatch" b ON b.id = c."importBatchId"
  WHERE c.published AND c."reviewStatus" IN ('reviewed', 'verified')
    AND (c."importBatchId" IS NULL OR (b.status = 'approved' AND b."allowPublication"));

CREATE VIEW b5_product_search AS
  SELECT id, "nameAr", "nameEn",
    b5_normalize(b5_product_text("nameAr", "nameEn", aliases)) AS search_text,
    b5_vector(b5_product_text("nameAr", "nameEn", aliases)) AS search_vector
  FROM "Product" WHERE published;

CREATE VIEW b5_hs_search AS
  SELECT h.id, h."nameAr", h."nameEn", h."countryCode", h.code, h.system, h.edition,
    b5_normalize(h.code || ' ' || h."nameAr" || ' ' || h."nameEn" || ' ' || h.system || ' ' || h.edition) AS search_text,
    b5_vector(h.code || ' ' || h."nameAr" || ' ' || h."nameEn" || ' ' || h.system || ' ' || h.edition) AS search_vector
  FROM "HsCode" h
  JOIN "Country" country ON country.code = h."countryCode" AND country.published
  WHERE h.published;

CREATE VIEW b5_category_search AS
  SELECT id, name_ar AS "nameAr", name_en AS "nameEn",
    b5_normalize(id || ' ' || name_ar || ' ' || name_en || ' ' || coalesce(description_ar, '') || ' ' || coalesce(description_en, '')) AS search_text,
    b5_vector(id || ' ' || name_ar || ' ' || name_en || ' ' || coalesce(description_ar, '') || ' ' || coalesce(description_en, '')) AS search_vector
  FROM service_categories WHERE published;
