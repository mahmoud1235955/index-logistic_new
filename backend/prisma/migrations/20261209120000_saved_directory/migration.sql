CREATE TABLE "SavedDirectoryItem" (
    "userId" UUID NOT NULL REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "kind" VARCHAR(7) NOT NULL CHECK ("kind" IN ('company', 'product')),
    "recordId" UUID NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY ("userId", "kind", "recordId")
);
CREATE INDEX "SavedDirectoryItem_userId_createdAt_idx" ON "SavedDirectoryItem"("userId", "createdAt");
