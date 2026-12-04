CREATE TYPE "NotificationKind" AS ENUM (
    'message', 'importerReply', 'secondFreeReply', 'conversationLocked', 'paymentSucceeded',
    'subscriptionActivated', 'subscriptionExpiring', 'subscriptionExpired', 'paymentFailed', 'paymentReversed',
    'opportunity', 'quotationResponse', 'accountUpdate'
);
CREATE TYPE "NotificationPlatform" AS ENUM ('android', 'ios', 'web');

CREATE TABLE "UserNotification" (
    "id" UUID NOT NULL PRIMARY KEY,
    "userId" UUID NOT NULL REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "kind" "NotificationKind" NOT NULL,
    "eventKey" VARCHAR(160) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "readAt" TIMESTAMP(3)
);
CREATE UNIQUE INDEX "UserNotification_userId_eventKey_key" ON "UserNotification"("userId", "eventKey");
CREATE INDEX "UserNotification_userId_createdAt_id_idx" ON "UserNotification"("userId", "createdAt", "id");
CREATE INDEX "UserNotification_userId_readAt_idx" ON "UserNotification"("userId", "readAt");

CREATE TABLE "NotificationPreference" (
    "userId" UUID NOT NULL PRIMARY KEY REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "email" BOOLEAN NOT NULL DEFAULT false,
    "push" BOOLEAN NOT NULL DEFAULT false
);

CREATE TABLE "NotificationDevice" (
    "id" UUID NOT NULL PRIMARY KEY,
    "userId" UUID NOT NULL REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "platform" "NotificationPlatform" NOT NULL,
    "tokenHash" CHAR(64) NOT NULL UNIQUE,
    "tokenCiphertext" BYTEA NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "NotificationDevice_userId_idx" ON "NotificationDevice"("userId");
