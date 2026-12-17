CREATE TABLE "PublicBusinessProfile" (
  "id" UUID NOT NULL PRIMARY KEY,
  "countryCode" VARCHAR(2) NOT NULL REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE,
  "normalizedName" VARCHAR(200) NOT NULL,
  "nameAr" VARCHAR(200) NOT NULL,
  "nameEn" VARCHAR(200) NOT NULL,
  "activityAr" VARCHAR(300) NOT NULL,
  "activityEn" VARCHAR(300) NOT NULL,
  "website" VARCHAR(254) NOT NULL,
  "approvalId" UUID NOT NULL,
  "approvedAt" DATE NOT NULL,
  "suspendedAt" TIMESTAMP(3)
);
CREATE UNIQUE INDEX "PublicBusinessProfile_countryCode_normalizedName_key" ON "PublicBusinessProfile"("countryCode", "normalizedName");
CREATE INDEX "PublicBusinessProfile_approvalId_idx" ON "PublicBusinessProfile"("approvalId");

CREATE TABLE "_PublicBusinessProfileToSector" (
  "A" UUID NOT NULL REFERENCES "PublicBusinessProfile"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "B" VARCHAR(6) NOT NULL REFERENCES "Sector"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "_PublicBusinessProfileToSector_AB_pkey" PRIMARY KEY ("A", "B")
);
CREATE INDEX "_PublicBusinessProfileToSector_B_index" ON "_PublicBusinessProfileToSector"("B");

CREATE TABLE "_PublicBusinessProfileToServiceCategory" (
  "A" UUID NOT NULL REFERENCES "PublicBusinessProfile"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "B" VARCHAR(6) NOT NULL REFERENCES "service_categories"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "_PublicBusinessProfileToServiceCategory_AB_pkey" PRIMARY KEY ("A", "B")
);
CREATE INDEX "_PublicBusinessProfileToServiceCategory_B_index" ON "_PublicBusinessProfileToServiceCategory"("B");

CREATE TABLE "_ProductToPublicBusinessProfile" (
  "A" UUID NOT NULL REFERENCES "Product"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "B" UUID NOT NULL REFERENCES "PublicBusinessProfile"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "_ProductToPublicBusinessProfile_AB_pkey" PRIMARY KEY ("A", "B")
);
CREATE INDEX "_ProductToPublicBusinessProfile_B_index" ON "_ProductToPublicBusinessProfile"("B");

-- The legacy view remains the authority for existing claims and transactional flows.
CREATE VIEW directory_company_search AS
  SELECT v.*, false AS editorial FROM b5_company_search v
  UNION ALL
  SELECT p.id, p."nameAr", p."nameEn", p."countryCode", 'reviewed'::"CompanyVerification",
    b5_normalize(p."activityAr" || ' ' || p."activityEn"),
    b5_normalize(p."nameAr" || ' ' || p."nameEn" || ' ' || p."activityAr" || ' ' || p."activityEn"),
    b5_vector(p."nameAr" || ' ' || p."nameEn" || ' ' || p."activityAr" || ' ' || p."activityEn"),
    true
  FROM "PublicBusinessProfile" p JOIN "Country" c ON c.code = p."countryCode" AND c.published
  WHERE p."suspendedAt" IS NULL;
