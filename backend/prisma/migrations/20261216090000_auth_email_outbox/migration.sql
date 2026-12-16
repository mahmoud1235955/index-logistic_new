CREATE TABLE "AuthEmailJob" (
  "id" UUID PRIMARY KEY,
  "payload" BYTEA NOT NULL,
  "challengeHash" CHAR(64),
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "availableAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "leaseUntil" TIMESTAMP(3)
);
CREATE INDEX "AuthEmailJob_availableAt_id_idx" ON "AuthEmailJob" ("availableAt", "id");
CREATE INDEX "AuthEmailJob_expiresAt_idx" ON "AuthEmailJob" ("expiresAt");
