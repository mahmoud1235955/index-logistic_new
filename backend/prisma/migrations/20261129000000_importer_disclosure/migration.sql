CREATE TYPE "ImporterDisclosureField" AS ENUM ('companyName', 'contactEmail', 'contactPhone', 'website');

CREATE TABLE "ImporterDisclosure" (
    "organizationId" UUID NOT NULL PRIMARY KEY REFERENCES "Organization"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "companyId" UUID NOT NULL REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "fields" "ImporterDisclosureField"[] NOT NULL,
    "companyRevision" INTEGER NOT NULL CHECK ("companyRevision" > 0),
    "authorizedBy" UUID NOT NULL,
    "authorizedAt" TIMESTAMP(3) NOT NULL,
    "approvedBy" UUID NOT NULL,
    "approvedAt" TIMESTAMP(3) NOT NULL,
    "approvalReference" VARCHAR(160) NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "revokedAt" TIMESTAMP(3),
    CONSTRAINT "importer_disclosure_approval" CHECK (
        "authorizedBy" <> "approvedBy" AND "authorizedAt" <= "approvedAt" AND "approvedAt" < "expiresAt"
        AND cardinality("fields") > 0 AND length(btrim("approvalReference")) > 0
    )
);
CREATE UNIQUE INDEX "ImporterDisclosure_companyId_key" ON "ImporterDisclosure"("companyId");
