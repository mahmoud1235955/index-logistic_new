-- CreateEnum
CREATE TYPE "EvidenceDocumentStatus" AS ENUM ('quarantined', 'clean', 'rejected', 'purged');

-- AlterTable
ALTER TABLE "User" ADD COLUMN     "evidenceOfficer" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "Session" ADD COLUMN     "staffMfaAt" TIMESTAMP(3);

-- AlterTable
ALTER TABLE "CommunityReport" ADD COLUMN     "snapshotLegalHold" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "snapshotPurgedAt" TIMESTAMP(3),
ADD COLUMN     "snapshotRetainUntil" TIMESTAMP(3);

-- AlterTable
ALTER TABLE "RepresentationEvidence" ADD COLUMN     "documentId" UUID;

-- CreateTable
CREATE TABLE "StaffFactor" (
    "userId" UUID NOT NULL,
    "encryptedSecret" BYTEA NOT NULL,
    "pendingUntil" TIMESTAMP(3) NOT NULL,
    "enabledAt" TIMESTAMP(3),
    "lastStep" BIGINT,

    CONSTRAINT "StaffFactor_pkey" PRIMARY KEY ("userId")
);

-- CreateTable
CREATE TABLE "StaffSecurityEvent" (
    "id" BIGSERIAL NOT NULL,
    "userId" UUID NOT NULL,
    "action" VARCHAR(32) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "StaffSecurityEvent_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "EvidenceDocument" (
    "id" UUID NOT NULL,
    "claimId" UUID NOT NULL,
    "applicantId" UUID NOT NULL,
    "assignedOfficerId" UUID,
    "encryptedContent" BYTEA,
    "checksum" CHAR(64) NOT NULL,
    "byteLength" INTEGER NOT NULL,
    "status" "EvidenceDocumentStatus" NOT NULL DEFAULT 'quarantined',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "scannedAt" TIMESTAMP(3),
    "retainUntil" TIMESTAMP(3) NOT NULL,
    "legalHold" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "EvidenceDocument_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "EvidenceAccessGrant" (
    "hash" CHAR(64) NOT NULL,
    "documentId" UUID NOT NULL,
    "actorId" UUID NOT NULL,
    "sessionId" UUID NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "EvidenceAccessGrant_pkey" PRIMARY KEY ("hash")
);

-- CreateTable
CREATE TABLE "EvidenceDocumentEvent" (
    "id" BIGSERIAL NOT NULL,
    "documentId" UUID NOT NULL,
    "actorId" UUID NOT NULL,
    "action" VARCHAR(32) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "EvidenceDocumentEvent_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "StaffSecurityEvent_userId_id_idx" ON "StaffSecurityEvent"("userId", "id");

-- CreateIndex
CREATE INDEX "EvidenceDocument_claimId_createdAt_idx" ON "EvidenceDocument"("claimId", "createdAt");

-- CreateIndex
CREATE INDEX "EvidenceDocument_retainUntil_legalHold_idx" ON "EvidenceDocument"("retainUntil", "legalHold");

-- CreateIndex
CREATE INDEX "EvidenceAccessGrant_documentId_expiresAt_idx" ON "EvidenceAccessGrant"("documentId", "expiresAt");

-- CreateIndex
CREATE INDEX "EvidenceDocumentEvent_documentId_id_idx" ON "EvidenceDocumentEvent"("documentId", "id");

-- CreateIndex
CREATE UNIQUE INDEX "RepresentationEvidence_documentId_key" ON "RepresentationEvidence"("documentId");

-- AddForeignKey
ALTER TABLE "StaffFactor" ADD CONSTRAINT "StaffFactor_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "StaffSecurityEvent" ADD CONSTRAINT "StaffSecurityEvent_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "EvidenceDocument" ADD CONSTRAINT "EvidenceDocument_claimId_fkey" FOREIGN KEY ("claimId") REFERENCES "CompanyClaim"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "EvidenceAccessGrant" ADD CONSTRAINT "EvidenceAccessGrant_documentId_fkey" FOREIGN KEY ("documentId") REFERENCES "EvidenceDocument"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "EvidenceDocumentEvent" ADD CONSTRAINT "EvidenceDocumentEvent_documentId_fkey" FOREIGN KEY ("documentId") REFERENCES "EvidenceDocument"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "RepresentationEvidence" ADD CONSTRAINT "RepresentationEvidence_documentId_fkey" FOREIGN KEY ("documentId") REFERENCES "EvidenceDocument"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "EvidenceDocument" ADD CONSTRAINT "private_evidence_content"
    CHECK (("status" IN ('quarantined','clean')) = ("encryptedContent" IS NOT NULL)
      AND "byteLength" BETWEEN 10 AND 2097152 AND checksum ~ '^[0-9a-f]{64}$');
CREATE TRIGGER staff_security_history_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON "StaffSecurityEvent"
    FOR EACH STATEMENT EXECUTE FUNCTION protect_claim_events();
CREATE TRIGGER evidence_history_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON "EvidenceDocumentEvent"
    FOR EACH STATEMENT EXECUTE FUNCTION protect_claim_events();

CREATE OR REPLACE FUNCTION protect_community_snapshot() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (to_jsonb(NEW) - ARRAY['state','decidedBy','appliedRestriction','snapshot','snapshotLegalHold','snapshotPurgedAt']) IS DISTINCT FROM
     (to_jsonb(OLD) - ARRAY['state','decidedBy','appliedRestriction','snapshot','snapshotLegalHold','snapshotPurgedAt']) THEN
    RAISE EXCEPTION 'Report evidence metadata is immutable';
  END IF;
  IF NEW.snapshot IS DISTINCT FROM OLD.snapshot OR NEW."snapshotPurgedAt" IS DISTINCT FROM OLD."snapshotPurgedAt" THEN
    IF OLD."snapshotPurgedAt" IS NOT NULL OR OLD."snapshotLegalHold" OR NEW."snapshotLegalHold"
      OR NEW.snapshot <> '{}'::jsonb OR NEW."snapshotPurgedAt" IS NULL
      OR OLD."snapshotRetainUntil" IS NULL OR OLD."snapshotRetainUntil" > CURRENT_TIMESTAMP AT TIME ZONE 'UTC'
      OR OLD.state NOT IN ('upheld','overturned') THEN
      RAISE EXCEPTION 'Report evidence is immutable until its retention policy permits purging';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

