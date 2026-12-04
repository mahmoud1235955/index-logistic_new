ALTER TYPE "FreightRequestStatus" ADD VALUE 'reviewing';
ALTER TYPE "FreightRequestStatus" ADD VALUE 'informationRequested';
ALTER TYPE "NotificationKind" ADD VALUE 'leopardRequestUpdate';
ALTER TABLE "FreightRequest" ADD COLUMN "leopardReviewConsentAt" TIMESTAMP(3);

CREATE TABLE "LeopardRequestUpdate" (
    "requestId" UUID NOT NULL REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    "revision" INTEGER NOT NULL,
    "actorId" UUID NOT NULL,
    "status" "FreightRequestStatus" NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY ("requestId", "revision")
);
