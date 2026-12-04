CREATE TYPE "DeliveryState" AS ENUM ('pending', 'delivered', 'failed', 'cancelled');

CREATE TABLE "NotificationDelivery" (
    "id" UUID NOT NULL PRIMARY KEY,
    "notificationId" UUID NOT NULL REFERENCES "UserNotification"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "channel" VARCHAR(10) NOT NULL CHECK ("channel" IN ('email', 'push')),
    "targetKey" VARCHAR(36) NOT NULL,
    "state" "DeliveryState" NOT NULL DEFAULT 'pending',
    "attempts" INTEGER NOT NULL DEFAULT 0 CHECK ("attempts" >= 0),
    "nextAttemptAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "leaseUntil" TIMESTAMP(3),
    "lastError" VARCHAR(40)
);
CREATE UNIQUE INDEX "NotificationDelivery_notificationId_channel_targetKey_key" ON "NotificationDelivery"("notificationId", "channel", "targetKey");
CREATE INDEX "NotificationDelivery_state_nextAttemptAt_idx" ON "NotificationDelivery"("state", "nextAttemptAt");
