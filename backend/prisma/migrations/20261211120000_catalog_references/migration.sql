BEGIN;

CREATE TYPE "CatalogReferenceStatus" AS ENUM ('draft', 'approved', 'rejected', 'retired');

CREATE TABLE "CatalogReference" (
    "id" UUID NOT NULL,
    "categoryId" VARCHAR(6) NOT NULL,
    "slug" VARCHAR(100) NOT NULL,
    "edition" VARCHAR(80) NOT NULL,
    "titleEn" VARCHAR(200) NOT NULL,
    "titleAr" VARCHAR(200) NOT NULL,
    "summaryEn" TEXT NOT NULL,
    "summaryAr" TEXT NOT NULL,
    "scope" JSONB NOT NULL,
    "sourceTitle" VARCHAR(200) NOT NULL,
    "sourceUrl" VARCHAR(550) NOT NULL,
    "rightsReference" VARCHAR(180) NOT NULL,
    "accessedOn" DATE NOT NULL,
    "effectiveFrom" DATE NOT NULL,
    "effectiveThrough" DATE NOT NULL,
    "synthetic" BOOLEAN NOT NULL DEFAULT false,
    "status" "CatalogReferenceStatus" NOT NULL DEFAULT 'draft',
    "submittedById" UUID NOT NULL,
    "reviewedById" UUID,
    "reviewedAt" TIMESTAMP(3),
    "retiredAt" TIMESTAMP(3),
    "retiredById" UUID,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "CatalogReference_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "CatalogReference_dates" CHECK ("effectiveFrom" <= "effectiveThrough"),
    CONSTRAINT "CatalogReference_independent_review" CHECK ("reviewedById" IS NULL OR "reviewedById" <> "submittedById"),
    CONSTRAINT "CatalogReference_review_state" CHECK (
      ("status" = 'draft' AND "reviewedById" IS NULL AND "reviewedAt" IS NULL AND "retiredAt" IS NULL AND "retiredById" IS NULL) OR
      ("status" IN ('approved', 'rejected') AND "reviewedById" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "retiredAt" IS NULL AND "retiredById" IS NULL) OR
      ("status" = 'retired' AND "reviewedById" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "retiredAt" IS NOT NULL AND "retiredById" IS NOT NULL)
    )
);

CREATE UNIQUE INDEX "CatalogReference_categoryId_slug_edition_key" ON "CatalogReference"("categoryId", "slug", "edition");
CREATE INDEX "CatalogReference_categoryId_status_id_idx" ON "CatalogReference"("categoryId", "status", "id");
ALTER TABLE "CatalogReference" ADD CONSTRAINT "CatalogReference_categoryId_fkey" FOREIGN KEY ("categoryId") REFERENCES "service_categories"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogReference" ADD CONSTRAINT "CatalogReference_submittedById_fkey" FOREIGN KEY ("submittedById") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogReference" ADD CONSTRAINT "CatalogReference_reviewedById_fkey" FOREIGN KEY ("reviewedById") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogReference" ADD CONSTRAINT "CatalogReference_retiredById_fkey" FOREIGN KEY ("retiredById") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

COMMIT;
