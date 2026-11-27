-- CreateEnum
CREATE TYPE "CommunityKind" AS ENUM ('offer', 'purchase', 'freight', 'opportunity', 'insight', 'question', 'job');

-- CreateEnum
CREATE TYPE "ContactState" AS ENUM ('pending', 'accepted', 'declined', 'closed');

-- CreateEnum
CREATE TYPE "CommunityReportState" AS ENUM ('open', 'dismissed', 'actioned', 'appealed', 'upheld', 'overturned');

-- AlterTable
ALTER TABLE "User" ADD COLUMN     "communityAppealReviewer" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "communityModerator" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "CommunityConsent" (
    "userId" UUID NOT NULL,
    "version" VARCHAR(20) NOT NULL,
    "posting" BOOLEAN NOT NULL,
    "contact" BOOLEAN NOT NULL,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "CommunityConsent_pkey" PRIMARY KEY ("userId")
);

-- CreateTable
CREATE TABLE "CommunityPost" (
    "id" UUID NOT NULL,
    "authorId" UUID NOT NULL,
    "organizationId" UUID NOT NULL,
    "kind" "CommunityKind" NOT NULL,
    "title" VARCHAR(120) NOT NULL,
    "description" VARCHAR(1500) NOT NULL,
    "countryCode" VARCHAR(2),
    "sectorId" VARCHAR(6),
    "product" VARCHAR(120),
    "quantity" VARCHAR(40),
    "unit" VARCHAR(25),
    "workMode" VARCHAR(20),
    "expiresAt" TIMESTAMP(3),
    "published" BOOLEAN NOT NULL DEFAULT false,
    "hiddenAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CommunityPost_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "MemberContact" (
    "id" UUID NOT NULL,
    "firstId" UUID NOT NULL,
    "secondId" UUID NOT NULL,
    "requesterId" UUID NOT NULL,
    "state" "ContactState" NOT NULL DEFAULT 'pending',
    "epoch" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MemberContact_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "MemberMessage" (
    "id" UUID NOT NULL,
    "contactId" UUID NOT NULL,
    "senderId" UUID NOT NULL,
    "epoch" INTEGER NOT NULL DEFAULT 1,
    "text" VARCHAR(1500) NOT NULL,
    "hiddenAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MemberMessage_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "MemberBlock" (
    "actorId" UUID NOT NULL,
    "targetId" UUID NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MemberBlock_pkey" PRIMARY KEY ("actorId","targetId")
);

-- CreateTable
CREATE TABLE "CommunityReport" (
    "id" UUID NOT NULL,
    "reporterId" UUID NOT NULL,
    "subjectId" UUID NOT NULL,
    "organizationId" UUID,
    "targetId" UUID NOT NULL,
    "targetType" VARCHAR(10) NOT NULL,
    "reason" VARCHAR(24) NOT NULL,
    "snapshot" JSONB NOT NULL,
    "snapshotHash" CHAR(64) NOT NULL,
    "state" "CommunityReportState" NOT NULL DEFAULT 'open',
    "decidedBy" UUID,
    "appliedRestriction" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CommunityReport_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "CommunityReportEvent" (
    "id" BIGSERIAL NOT NULL,
    "reportId" UUID NOT NULL,
    "actorId" UUID NOT NULL,
    "action" VARCHAR(24) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "CommunityReportEvent_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "CommunityPost_published_kind_id_idx" ON "CommunityPost"("published", "kind", "id");

-- CreateIndex
CREATE INDEX "CommunityPost_authorId_id_idx" ON "CommunityPost"("authorId", "id");

-- CreateIndex
CREATE INDEX "MemberContact_secondId_id_idx" ON "MemberContact"("secondId", "id");

-- CreateIndex
CREATE UNIQUE INDEX "MemberContact_firstId_secondId_key" ON "MemberContact"("firstId", "secondId");

-- CreateIndex
CREATE INDEX "MemberMessage_contactId_createdAt_id_idx" ON "MemberMessage"("contactId", "createdAt", "id");

-- CreateIndex
CREATE INDEX "MemberMessage_senderId_createdAt_idx" ON "MemberMessage"("senderId", "createdAt");

-- CreateIndex
CREATE INDEX "MemberBlock_targetId_actorId_idx" ON "MemberBlock"("targetId", "actorId");

-- CreateIndex
CREATE INDEX "CommunityReport_state_id_idx" ON "CommunityReport"("state", "id");

-- CreateIndex
CREATE INDEX "CommunityReport_targetType_targetId_idx" ON "CommunityReport"("targetType", "targetId");

-- CreateIndex
CREATE UNIQUE INDEX "CommunityReport_reporterId_targetType_targetId_key" ON "CommunityReport"("reporterId", "targetType", "targetId");

-- CreateIndex
CREATE INDEX "CommunityReportEvent_reportId_id_idx" ON "CommunityReportEvent"("reportId", "id");

-- AddForeignKey
ALTER TABLE "CommunityConsent" ADD CONSTRAINT "CommunityConsent_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CommunityPost" ADD CONSTRAINT "CommunityPost_authorId_fkey" FOREIGN KEY ("authorId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CommunityPost" ADD CONSTRAINT "CommunityPost_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "MemberMessage" ADD CONSTRAINT "MemberMessage_contactId_fkey" FOREIGN KEY ("contactId") REFERENCES "MemberContact"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CommunityReportEvent" ADD CONSTRAINT "CommunityReportEvent_reportId_fkey" FOREIGN KEY ("reportId") REFERENCES "CommunityReport"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "MemberContact" ADD CONSTRAINT "member_contact_pair" CHECK ("firstId" < "secondId" AND "requesterId" IN ("firstId","secondId") AND epoch > 0);
ALTER TABLE "MemberBlock" ADD CONSTRAINT "member_block_distinct" CHECK ("actorId" <> "targetId");
ALTER TABLE "CommunityReport" ADD CONSTRAINT "community_report_target" CHECK ("reporterId" <> "subjectId" AND "targetType" IN ('post','message'));
CREATE TRIGGER community_report_events_immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON "CommunityReportEvent" FOR EACH STATEMENT EXECUTE FUNCTION protect_claim_events();
CREATE FUNCTION protect_community_snapshot() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (to_jsonb(NEW) - ARRAY['state','decidedBy','appliedRestriction']) IS DISTINCT FROM
     (to_jsonb(OLD) - ARRAY['state','decidedBy','appliedRestriction']) THEN
    RAISE EXCEPTION 'Report evidence is immutable';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER community_snapshot_immutable BEFORE UPDATE ON "CommunityReport" FOR EACH ROW EXECUTE FUNCTION protect_community_snapshot();
