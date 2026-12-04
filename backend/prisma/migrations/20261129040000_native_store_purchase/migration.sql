CREATE TABLE "StorePurchase" (
  provider VARCHAR(16) NOT NULL, "subscriptionHash" CHAR(64) NOT NULL,
  "entitlementId" UUID NOT NULL REFERENCES "SubscriptionEntitlement"(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  "verifiedAt" TIMESTAMP(3) NOT NULL,
  PRIMARY KEY (provider, "subscriptionHash")
);
CREATE UNIQUE INDEX "StorePurchase_entitlementId_key" ON "StorePurchase" ("entitlementId");
