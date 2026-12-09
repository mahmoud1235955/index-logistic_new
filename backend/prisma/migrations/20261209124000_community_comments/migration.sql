CREATE TABLE "CommunityComment" (
  "id" UUID PRIMARY KEY,
  "postId" UUID NOT NULL REFERENCES "CommunityPost"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "authorId" UUID NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "parentId" UUID,
  "body" VARCHAR(1000) NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "hiddenAt" TIMESTAMP(3),
  "withdrawnAt" TIMESTAMP(3),
  CONSTRAINT "CommunityComment_postId_id_key" UNIQUE ("postId", "id"),
  CONSTRAINT "CommunityComment_postId_parentId_fkey" FOREIGN KEY ("postId", "parentId")
    REFERENCES "CommunityComment"("postId", "id") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "CommunityComment_postId_parentId_id_idx" ON "CommunityComment"("postId", "parentId", "id");
CREATE INDEX "CommunityComment_authorId_createdAt_idx" ON "CommunityComment"("authorId", "createdAt");
ALTER TABLE "CommunityReport" DROP CONSTRAINT "community_report_target";
ALTER TABLE "CommunityReport" ADD CONSTRAINT "community_report_target"
  CHECK ("reporterId" <> "subjectId" AND "targetType" IN ('post','message','comment'));
