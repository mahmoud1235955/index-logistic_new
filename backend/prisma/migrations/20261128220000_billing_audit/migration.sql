ALTER TABLE "User" ADD COLUMN "billingAdministrator" BOOLEAN NOT NULL DEFAULT false;

CREATE TABLE "BillingAuditEvent" (
    "id" UUID NOT NULL PRIMARY KEY,
    "actorId" UUID NOT NULL,
    "action" VARCHAR(40) NOT NULL,
    "subject" VARCHAR(40) NOT NULL,
    "details" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "BillingAuditEvent_createdAt_idx" ON "BillingAuditEvent"("createdAt");
