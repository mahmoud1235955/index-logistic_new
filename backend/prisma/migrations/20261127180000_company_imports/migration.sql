-- CreateEnum
CREATE TYPE "ImportStatus" AS ENUM ('uploaded', 'validated', 'applied', 'approved', 'rolledBack');

-- AlterTable
ALTER TABLE "Company" ADD COLUMN     "contactEmail" VARCHAR(254),
ADD COLUMN     "contactPhone" VARCHAR(24),
ADD COLUMN     "importBatchId" UUID,
ADD COLUMN     "importRowNumber" INTEGER,
ADD COLUMN     "website" VARCHAR(254);

-- CreateTable
CREATE TABLE "ImportBatch" (
    "id" UUID NOT NULL,
    "organizationId" UUID NOT NULL,
    "idempotencyKey" UUID NOT NULL,
    "requestHash" CHAR(64) NOT NULL,
    "contentHash" CHAR(64) NOT NULL,
    "fileName" VARCHAR(150) NOT NULL,
    "fileSize" INTEGER NOT NULL,
    "source" VARCHAR(200) NOT NULL,
    "sourceReference" VARCHAR(300) NOT NULL,
    "license" VARCHAR(300) NOT NULL,
    "allowPublication" BOOLEAN NOT NULL DEFAULT false,
    "status" "ImportStatus" NOT NULL DEFAULT 'uploaded',
    "createdBy" UUID NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "appliedAt" TIMESTAMP(3),
    "appliedBy" UUID,
    "reviewedAt" TIMESTAMP(3),
    "reviewedBy" UUID,
    "reviewReference" VARCHAR(300),
    "reviewPublicSource" VARCHAR(200),
    "rolledBackAt" TIMESTAMP(3),
    "rolledBackBy" UUID,
    "rowCount" INTEGER NOT NULL,
    "createdCount" INTEGER NOT NULL DEFAULT 0,
    "headers" TEXT[],
    "rows" JSONB,
    "mapping" JSONB,
    "errors" JSONB,

    CONSTRAINT "ImportBatch_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "ImportBatch_organizationId_createdAt_idx" ON "ImportBatch"("organizationId", "createdAt");

-- CreateIndex
CREATE INDEX "ImportBatch_status_createdAt_idx" ON "ImportBatch"("status", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "ImportBatch_organizationId_idempotencyKey_key" ON "ImportBatch"("organizationId", "idempotencyKey");

-- CreateIndex
CREATE INDEX "Company_importBatchId_idx" ON "Company"("importBatchId");

-- CreateIndex
CREATE UNIQUE INDEX "Company_importBatchId_importRowNumber_key" ON "Company"("importBatchId", "importRowNumber");

-- AddForeignKey
ALTER TABLE "Company" ADD CONSTRAINT "Company_importBatchId_fkey" FOREIGN KEY ("importBatchId") REFERENCES "ImportBatch"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ImportBatch" ADD CONSTRAINT "ImportBatch_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES "Organization"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ImportBatch" ADD CONSTRAINT "import_bounds" CHECK ("fileSize" BETWEEN 1 AND 1048576 AND "rowCount" BETWEEN 1 AND 200 AND "createdCount" BETWEEN 0 AND "rowCount");
ALTER TABLE "ImportBatch" ADD CONSTRAINT "import_approval" CHECK ("status" <> 'approved' OR ("allowPublication" AND "reviewedAt" IS NOT NULL AND "reviewedBy" IS NOT NULL AND "reviewReference" IS NOT NULL AND "reviewPublicSource" IS NOT NULL));
ALTER TABLE "Company" ADD CONSTRAINT "import_row_number" CHECK ("importBatchId" IS NULL OR ("importRowNumber" IS NOT NULL AND "importRowNumber" BETWEEN 2 AND 201));
