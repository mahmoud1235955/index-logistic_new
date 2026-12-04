CREATE TABLE "DisclosureRequest" (
  id UUID PRIMARY KEY, "organizationId" UUID NOT NULL, "companyId" UUID NOT NULL,
  "companyRevision" INTEGER NOT NULL, fields "ImporterDisclosureField"[] NOT NULL,
  "authorizedBy" UUID NOT NULL, "authorizedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "expiresAt" TIMESTAMP(3) NOT NULL, state VARCHAR(12) NOT NULL DEFAULT 'pending'
    CHECK (state IN ('pending', 'approved', 'rejected', 'revoked'))
);
CREATE INDEX "DisclosureRequest_organizationId_authorizedAt_idx" ON "DisclosureRequest" ("organizationId", "authorizedAt");
CREATE TABLE "DisclosureAudit" (
  id UUID PRIMARY KEY, "organizationId" UUID NOT NULL, "actorId" UUID NOT NULL,
  action VARCHAR(30) NOT NULL, "requestId" UUID, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "DisclosureAudit_organizationId_createdAt_idx" ON "DisclosureAudit" ("organizationId", "createdAt");
