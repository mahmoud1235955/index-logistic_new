-- CreateEnum
CREATE TYPE "ClaimState" AS ENUM ('pending', 'needsEvidence', 'approved', 'rejected', 'disputed', 'appealed', 'revoked');

-- AlterTable
ALTER TABLE "User" ADD COLUMN     "claimReviewer" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "CompanyClaim" (
    "id" UUID NOT NULL,
    "companyId" UUID NOT NULL,
    "applicantId" UUID NOT NULL,
    "state" "ClaimState" NOT NULL DEFAULT 'pending',
    "decisionBy" UUID,
    "evidenceId" UUID,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "CompanyClaim_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "RepresentationEvidence" (
    "id" UUID NOT NULL,
    "companyId" UUID NOT NULL,
    "applicantId" UUID NOT NULL,
    "domain" VARCHAR(253) NOT NULL,
    "reference" VARCHAR(120) NOT NULL,
    "verifiedBy" UUID NOT NULL,
    "verifiedAt" TIMESTAMP(3) NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "revokedAt" TIMESTAMP(3),

    CONSTRAINT "RepresentationEvidence_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ClaimEvent" (
    "id" BIGSERIAL NOT NULL,
    "claimId" UUID NOT NULL,
    "actorId" UUID NOT NULL,
    "action" VARCHAR(40) NOT NULL,
    "reason" VARCHAR(40),
    "evidenceId" UUID,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ClaimEvent_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "CompanyClaim_evidenceId_key" ON "CompanyClaim"("evidenceId");

-- CreateIndex
CREATE INDEX "CompanyClaim_applicantId_id_idx" ON "CompanyClaim"("applicantId", "id");

-- CreateIndex
CREATE INDEX "CompanyClaim_state_id_idx" ON "CompanyClaim"("state", "id");

-- CreateIndex
CREATE UNIQUE INDEX "CompanyClaim_companyId_applicantId_key" ON "CompanyClaim"("companyId", "applicantId");

-- CreateIndex
CREATE INDEX "RepresentationEvidence_companyId_applicantId_verifiedAt_idx" ON "RepresentationEvidence"("companyId", "applicantId", "verifiedAt");

-- CreateIndex
CREATE INDEX "ClaimEvent_actorId_createdAt_idx" ON "ClaimEvent"("actorId", "createdAt");

-- CreateIndex
CREATE INDEX "ClaimEvent_claimId_id_idx" ON "ClaimEvent"("claimId", "id");

-- AddForeignKey
ALTER TABLE "CompanyClaim" ADD CONSTRAINT "CompanyClaim_companyId_fkey" FOREIGN KEY ("companyId") REFERENCES "Company"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CompanyClaim" ADD CONSTRAINT "CompanyClaim_evidenceId_fkey" FOREIGN KEY ("evidenceId") REFERENCES "RepresentationEvidence"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ClaimEvent" ADD CONSTRAINT "ClaimEvent_claimId_fkey" FOREIGN KEY ("claimId") REFERENCES "CompanyClaim"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
CREATE UNIQUE INDEX "company_one_open_claim" ON "CompanyClaim" ("companyId") WHERE state IN ('pending','needsEvidence','approved','disputed','appealed');
ALTER TABLE "RepresentationEvidence" ADD CONSTRAINT "representation_evidence_valid" CHECK ("expiresAt" > "verifiedAt" AND domain=lower(domain) AND length(btrim(reference)) > 0);
ALTER TABLE "CompanyClaim" ADD CONSTRAINT "approved_claim_requires_evidence" CHECK (state <> 'approved' OR ("decisionBy" IS NOT NULL AND "evidenceId" IS NOT NULL));
CREATE FUNCTION protect_claim_events() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Claim history is append-only';
END;
$$;
CREATE TRIGGER claim_events_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON "ClaimEvent" FOR EACH STATEMENT EXECUTE FUNCTION protect_claim_events();
