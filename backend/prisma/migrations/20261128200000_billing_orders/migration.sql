CREATE TYPE "BillingState" AS ENUM ('pending', 'paid', 'failed', 'cancelled', 'refunded', 'disputed');

CREATE TABLE "BillingOrder" (
    "id" UUID NOT NULL PRIMARY KEY,
    "organizationId" UUID NOT NULL,
    "requestedBy" UUID NOT NULL,
    "entitlementId" UUID NOT NULL REFERENCES "SubscriptionEntitlement"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    "provider" VARCHAR(30) NOT NULL,
    "providerOrderId" VARCHAR(60),
    "paidTransactionId" VARCHAR(60),
    "state" "BillingState" NOT NULL DEFAULT 'pending',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL
);

CREATE TABLE "BillingEvent" (
    "orderId" UUID NOT NULL REFERENCES "BillingOrder"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    "providerTransactionId" VARCHAR(60) NOT NULL,
    "state" "BillingState" NOT NULL,
    "receivedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY ("orderId", "providerTransactionId", "state")
);

CREATE UNIQUE INDEX "BillingOrder_entitlementId_key" ON "BillingOrder"("entitlementId");
CREATE UNIQUE INDEX "BillingOrder_provider_providerOrderId_key" ON "BillingOrder"("provider", "providerOrderId");
CREATE UNIQUE INDEX "BillingOrder_provider_paidTransactionId_key" ON "BillingOrder"("provider", "paidTransactionId");
CREATE INDEX "BillingOrder_organizationId_createdAt_idx" ON "BillingOrder"("organizationId", "createdAt");
