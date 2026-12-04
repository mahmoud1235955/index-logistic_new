-- CreateEnum
CREATE TYPE "TradeDirection" AS ENUM ('import', 'export');

-- AlterTable
ALTER TABLE "Country" ADD COLUMN     "region" VARCHAR(20);

-- AlterTable
ALTER TABLE "TradeEvidence" ADD COLUMN     "explorerBatchId" UUID,
ADD COLUMN     "explorerHsCodeId" UUID,
ADD COLUMN     "explorerPostId" UUID,
ADD COLUMN     "explorerReviewer" UUID,
ADD COLUMN     "explorerRole" "CommercialRole";

-- CreateTable
CREATE TABLE "NationalTradeRecord" (
    "id" UUID NOT NULL,
    "reporterCode" VARCHAR(2) NOT NULL,
    "direction" "TradeDirection" NOT NULL,
    "originCode" VARCHAR(2) NOT NULL,
    "destinationCode" VARCHAR(2) NOT NULL,
    "productId" UUID NOT NULL,
    "hsCodeId" UUID NOT NULL,
    "periodStart" DATE NOT NULL,
    "periodEnd" DATE NOT NULL,
    "value" DECIMAL(24,6),
    "currency" VARCHAR(3),
    "quantity" DECIMAL(24,6),
    "unit" VARCHAR(30),
    "source" VARCHAR(120) NOT NULL,
    "identity" CHAR(64) NOT NULL,
    "reviewedAt" TIMESTAMP(3) NOT NULL,
    "reviewedBy" UUID NOT NULL,
    "batchId" UUID NOT NULL,

    CONSTRAINT "NationalTradeRecord_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "TradeExplorerBatch" (
    "id" UUID NOT NULL,
    "submittedBy" UUID NOT NULL,
    "reviewedBy" UUID,
    "state" VARCHAR(15) NOT NULL DEFAULT 'pending',
    "licenseReference" VARCHAR(160) NOT NULL,
    "rows" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "reviewedAt" TIMESTAMP(3),
    "revokedBy" UUID,
    "revokedAt" TIMESTAMP(3),

    CONSTRAINT "TradeExplorerBatch_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "NationalTradeRecord_identity_key" ON "NationalTradeRecord"("identity");

-- CreateIndex
CREATE INDEX "NationalTradeRecord_reporterCode_direction_id_idx" ON "NationalTradeRecord"("reporterCode", "direction", "id");

-- CreateIndex
CREATE INDEX "NationalTradeRecord_reporterCode_direction_originCode_desti_idx" ON "NationalTradeRecord"("reporterCode", "direction", "originCode", "destinationCode", "periodStart");

-- CreateIndex
CREATE INDEX "NationalTradeRecord_productId_reporterCode_direction_idx" ON "NationalTradeRecord"("productId", "reporterCode", "direction");

-- CreateIndex
CREATE INDEX "TradeExplorerBatch_state_createdAt_idx" ON "TradeExplorerBatch"("state", "createdAt");

-- CreateIndex
CREATE INDEX "TradeEvidence_originCode_observedOn_id_idx" ON "TradeEvidence"("originCode", "observedOn", "id");

-- CreateIndex
CREATE INDEX "TradeEvidence_destinationCode_observedOn_id_idx" ON "TradeEvidence"("destinationCode", "observedOn", "id");

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_explorerHsCodeId_fkey" FOREIGN KEY ("explorerHsCodeId") REFERENCES "HsCode"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_explorerBatchId_fkey" FOREIGN KEY ("explorerBatchId") REFERENCES "TradeExplorerBatch"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "NationalTradeRecord_originCode_fkey" FOREIGN KEY ("originCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "NationalTradeRecord_destinationCode_fkey" FOREIGN KEY ("destinationCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "NationalTradeRecord_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "NationalTradeRecord_hsCodeId_fkey" FOREIGN KEY ("hsCodeId") REFERENCES "HsCode"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "NationalTradeRecord_batchId_fkey" FOREIGN KEY ("batchId") REFERENCES "TradeExplorerBatch"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "trade_statistics_route_and_period" CHECK (
  "originCode" <> "destinationCode" AND "periodStart" <= "periodEnd"
  AND "reporterCode" = CASE WHEN direction = 'import' THEN "destinationCode" ELSE "originCode" END
);
ALTER TABLE "NationalTradeRecord" ADD CONSTRAINT "trade_statistics_units" CHECK (
  (value IS NULL) = (currency IS NULL) AND (quantity IS NULL) = (unit IS NULL)
  AND (value IS NULL OR value >= 0) AND (quantity IS NULL OR quantity >= 0)
);
ALTER TABLE "TradeExplorerBatch" ADD CONSTRAINT "trade_explorer_independent_review" CHECK (
  state IN ('pending', 'approved', 'rejected', 'revoked')
  AND ("reviewedBy" IS NULL OR "reviewedBy" <> "submittedBy")
);
