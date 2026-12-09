CREATE TABLE "CommunityAttachment" (
  "id" UUID PRIMARY KEY,
  "uploaderId" UUID NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "postId" UUID REFERENCES "CommunityPost"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "contactId" UUID REFERENCES "MemberContact"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "contactEpoch" INTEGER,
  "mime" VARCHAR(100) NOT NULL,
  "byteLength" INTEGER NOT NULL CHECK ("byteLength" BETWEEN 1 AND 10485760),
  "content" BYTEA,
  "approvedAt" TIMESTAMP(3),
  "approvedBy" UUID,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "retainUntil" TIMESTAMP(3),
  "legalHold" BOOLEAN NOT NULL DEFAULT false,
  "deletedAt" TIMESTAMP(3),
  CHECK (("postId" IS NOT NULL AND "contactId" IS NULL AND "contactEpoch" IS NULL AND "retainUntil" IS NULL)
    OR ("postId" IS NULL AND "contactId" IS NOT NULL AND "contactEpoch" IS NOT NULL AND "retainUntil" IS NOT NULL))
);
CREATE INDEX "CommunityAttachment_uploaderId_createdAt_idx" ON "CommunityAttachment"("uploaderId", "createdAt");
CREATE INDEX "CommunityAttachment_postId_id_idx" ON "CommunityAttachment"("postId", "id");
CREATE INDEX "CommunityAttachment_contactId_id_idx" ON "CommunityAttachment"("contactId", "id");
CREATE INDEX "CommunityAttachment_retainUntil_idx" ON "CommunityAttachment"("retainUntil");
CREATE TABLE "QuoteInteractionReview" (
  "id" UUID PRIMARY KEY,
  "companyId" UUID NOT NULL,
  "reviewerId" UUID NOT NULL,
  "buyerId" UUID NOT NULL,
  "requestId" UUID NOT NULL,
  "providerId" UUID NOT NULL,
  "quotationVersion" INTEGER NOT NULL,
  "responsiveness" INTEGER NOT NULL CHECK ("responsiveness" BETWEEN 1 AND 5),
  "communication" INTEGER NOT NULL CHECK ("communication" BETWEEN 1 AND 5),
  "professionalism" INTEGER NOT NULL CHECK ("professionalism" BETWEEN 1 AND 5),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "hiddenAt" TIMESTAMP(3),
  CONSTRAINT "QuoteInteractionReview_companyId_fkey" FOREIGN KEY ("companyId") REFERENCES "Company"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "QuoteInteractionReview_reviewerId_fkey" FOREIGN KEY ("reviewerId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "QuoteInteractionReview_buyerId_fkey" FOREIGN KEY ("buyerId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "QuoteInteractionReview_requestId_fkey" FOREIGN KEY ("requestId") REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "quote_interaction_review_quotation_fkey" FOREIGN KEY ("requestId", "providerId", "quotationVersion")
    REFERENCES "FreightQuotation"("requestId", "providerId", "version") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "QuoteInteractionReview_buyerId_requestId_providerId_key" UNIQUE ("buyerId", "requestId", "providerId")
);
CREATE INDEX "QuoteInteractionReview_companyId_id_idx" ON "QuoteInteractionReview"("companyId", "id");
ALTER TABLE "CommunityReport" DROP CONSTRAINT "community_report_target";
ALTER TABLE "CommunityReport" ADD CONSTRAINT "community_report_target"
  CHECK ("reporterId" <> "subjectId" AND "targetType" IN ('post','message','comment','review','attachment'));
ALTER TABLE "CommunityAttachment" ADD COLUMN "hiddenAt" TIMESTAMP(3), ADD COLUMN "purgedAt" TIMESTAMP(3);
CREATE TABLE "CommunityAttachmentEvent" (
  "id" UUID PRIMARY KEY,
  "attachmentId" UUID NOT NULL REFERENCES "CommunityAttachment"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "actorId" UUID NOT NULL,
  "action" VARCHAR(12) NOT NULL CHECK ("action" IN ('preview','approve','reject','hold','release')),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "CommunityAttachmentEvent_attachmentId_actorId_action_idx"
  ON "CommunityAttachmentEvent"("attachmentId", "actorId", "action");
