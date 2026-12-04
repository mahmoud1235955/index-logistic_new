-- CreateEnum
CREATE TYPE "CommercialRole" AS ENUM ('supplier', 'importer');

-- CreateEnum
CREATE TYPE "SubscriptionState" AS ENUM ('pending', 'active', 'expired', 'cancelled', 'failed', 'refunded', 'disputed');

-- AlterTable
ALTER TABLE "MemberContact" ADD COLUMN     "commercialPairId" UUID,
ADD COLUMN     "importerUserId" UUID;

-- AlterTable
ALTER TABLE "MemberMessage" ADD COLUMN     "clientMessageId" UUID,
ADD COLUMN     "freeReadable" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "CommercialProfile" (
    "organizationId" UUID NOT NULL,
    "role" "CommercialRole" NOT NULL,
    "approvedAt" TIMESTAMP(3) NOT NULL,
    "revokedAt" TIMESTAMP(3),

    CONSTRAINT "CommercialProfile_pkey" PRIMARY KEY ("organizationId")
);

-- CreateTable
CREATE TABLE "CommercialConversationPair" (
    "id" UUID NOT NULL,
    "supplierOrganizationId" UUID NOT NULL,
    "importerOrganizationId" UUID NOT NULL,
    "importerReplies" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "CommercialConversationPair_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SubscriptionPlan" (
    "id" VARCHAR(40) NOT NULL,
    "currency" CHAR(3) NOT NULL,
    "monthlyMinor" INTEGER NOT NULL,
    "enabled" BOOLEAN NOT NULL DEFAULT true,

    CONSTRAINT "SubscriptionPlan_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SubscriptionEntitlement" (
    "id" UUID NOT NULL,
    "organizationId" UUID NOT NULL,
    "planId" VARCHAR(40) NOT NULL,
    "currency" CHAR(3) NOT NULL,
    "monthlyMinor" INTEGER NOT NULL,
    "state" "SubscriptionState" NOT NULL DEFAULT 'pending',
    "startsAt" TIMESTAMP(3),
    "expiresAt" TIMESTAMP(3),
    "revokedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SubscriptionEntitlement_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "CommercialConversationPair_importerOrganizationId_idx" ON "CommercialConversationPair"("importerOrganizationId");

-- CreateIndex
CREATE UNIQUE INDEX "CommercialConversationPair_supplierOrganizationId_importerO_key" ON "CommercialConversationPair"("supplierOrganizationId", "importerOrganizationId");

-- CreateIndex
CREATE INDEX "SubscriptionEntitlement_organizationId_state_expiresAt_idx" ON "SubscriptionEntitlement"("organizationId", "state", "expiresAt");

-- CreateIndex
CREATE INDEX "MemberContact_commercialPairId_idx" ON "MemberContact"("commercialPairId");

-- CreateIndex
CREATE UNIQUE INDEX "MemberMessage_contactId_senderId_clientMessageId_key" ON "MemberMessage"("contactId", "senderId", "clientMessageId");

-- AddForeignKey
ALTER TABLE "CommercialProfile" ADD CONSTRAINT "CommercialProfile_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CommercialConversationPair" ADD CONSTRAINT "CommercialConversationPair_supplierOrganizationId_fkey" FOREIGN KEY ("supplierOrganizationId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CommercialConversationPair" ADD CONSTRAINT "CommercialConversationPair_importerOrganizationId_fkey" FOREIGN KEY ("importerOrganizationId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "SubscriptionEntitlement" ADD CONSTRAINT "SubscriptionEntitlement_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES "Organization"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "SubscriptionEntitlement" ADD CONSTRAINT "SubscriptionEntitlement_planId_fkey" FOREIGN KEY ("planId") REFERENCES "SubscriptionPlan"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "MemberContact" ADD CONSTRAINT "MemberContact_commercialPairId_fkey" FOREIGN KEY ("commercialPairId") REFERENCES "CommercialConversationPair"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "MemberContact" ADD CONSTRAINT "commercial_contact_participants" CHECK (
    ("commercialPairId" IS NULL AND "importerUserId" IS NULL) OR
    ("commercialPairId" IS NOT NULL AND "importerUserId" IS NOT NULL AND "importerUserId" IN ("firstId", "secondId"))
);
ALTER TABLE "CommercialConversationPair" ADD CONSTRAINT "commercial_pair_valid" CHECK (
    "supplierOrganizationId" <> "importerOrganizationId" AND "importerReplies" >= 0
);
ALTER TABLE "SubscriptionPlan" ADD CONSTRAINT "subscription_plan_price" CHECK ("monthlyMinor" > 0 AND currency ~ '^[A-Z]{3}$');
ALTER TABLE "SubscriptionEntitlement" ADD CONSTRAINT "subscription_entitlement_terms" CHECK (
    "monthlyMinor" > 0 AND currency ~ '^[A-Z]{3}$' AND
    (state <> 'active' OR ("startsAt" IS NOT NULL AND "expiresAt" IS NOT NULL AND "startsAt" < "expiresAt"))
);

INSERT INTO "SubscriptionPlan" (id, currency, "monthlyMinor") VALUES ('supplier-monthly', 'USD', 1000);
