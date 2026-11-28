-- CreateEnum
CREATE TYPE "FreightRequestStatus" AS ENUM ('draft', 'submitted', 'closed');

-- AlterTable
ALTER TABLE "CommunityPost" ADD COLUMN     "tradeDirection" VARCHAR(6);

-- CreateTable
CREATE TABLE "FreightRequest" (
    "id" UUID NOT NULL,
    "ownerId" UUID NOT NULL,
    "providerIds" UUID[] NOT NULL DEFAULT ARRAY[]::UUID[],
    "leopardService" VARCHAR(12),
    "consentAt" TIMESTAMP(3),
    "consentBy" UUID,
    "payload" JSONB NOT NULL,
    "status" "FreightRequestStatus" NOT NULL DEFAULT 'draft',
    "revision" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "submittedAt" TIMESTAMP(3),

    CONSTRAINT "FreightRequest_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "FreightQuotation" (
    "requestId" UUID NOT NULL,
    "version" INTEGER NOT NULL,
    "currency" CHAR(3) NOT NULL,
    "amount" DECIMAL(18,4) NOT NULL,
    "terms" VARCHAR(700) NOT NULL,
    "validUntil" TIMESTAMP(3) NOT NULL,
    "providerId" UUID NOT NULL,
    "submittedBy" UUID NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "FreightQuotation_pkey" PRIMARY KEY ("requestId","providerId","version")
);

-- CreateIndex
CREATE INDEX "FreightRequest_ownerId_createdAt_id_idx" ON "FreightRequest"("ownerId", "createdAt", "id");

-- CreateIndex
CREATE INDEX "FreightRequest_providerIds_idx" ON "FreightRequest" USING GIN ("providerIds");

-- AddForeignKey
ALTER TABLE "FreightRequest" ADD CONSTRAINT "FreightRequest_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "FreightQuotation" ADD CONSTRAINT "FreightQuotation_requestId_fkey" FOREIGN KEY ("requestId") REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "CommunityPost" ADD CONSTRAINT "community_trade_direction"
    CHECK ("tradeDirection" IS NULL OR ("tradeDirection" IN ('import','export') AND kind = 'purchase'));
ALTER TABLE "FreightRequest" ADD CONSTRAINT "freight_submission"
    CHECK (revision > 0 AND cardinality("providerIds") <= 5 AND NOT ("ownerId" = ANY("providerIds"))
      AND (("submittedAt" IS NULL AND cardinality("providerIds") = 0 AND "consentAt" IS NULL AND "consentBy" IS NULL)
        OR ("submittedAt" IS NOT NULL AND status <> 'draft' AND
          (("leopardService" IS NULL AND cardinality("providerIds") > 0 AND "consentAt" IS NULL AND "consentBy" IS NULL)
            OR ("leopardService" IS NOT NULL AND cardinality("providerIds") = 0 AND "consentAt" IS NOT NULL AND "consentBy" IS NOT NULL))))
      AND (status <> 'submitted' OR "submittedAt" IS NOT NULL));
ALTER TABLE "FreightQuotation" ADD CONSTRAINT "freight_quote_values"
    CHECK (version BETWEEN 1 AND 25 AND amount > 0 AND currency ~ '^[A-Z]{3}$' AND "validUntil" > "createdAt");

CREATE FUNCTION protect_freight_versions() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Quotation versions are append-only';
END;
$$;
CREATE TRIGGER freight_versions_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON "FreightQuotation"
    FOR EACH STATEMENT EXECUTE FUNCTION protect_freight_versions();
