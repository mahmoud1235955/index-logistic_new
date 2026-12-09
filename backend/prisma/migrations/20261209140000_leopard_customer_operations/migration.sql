CREATE TABLE "LeopardCustomerEvent" (
  "id" UUID PRIMARY KEY,
  "requestId" UUID NOT NULL REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "actorId" UUID NOT NULL,
  "eventKey" UUID NOT NULL,
  "kind" VARCHAR(20) NOT NULL CHECK ("kind" IN ('shipment','quotation','supportCustomer','supportReply')),
  "payload" JSONB NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX "LeopardCustomerEvent_requestId_eventKey_key" ON "LeopardCustomerEvent"("requestId","eventKey");
CREATE INDEX "LeopardCustomerEvent_requestId_kind_createdAt_idx" ON "LeopardCustomerEvent"("requestId","kind","createdAt");

CREATE TABLE "LeopardCustomerDocument" (
  "id" UUID PRIMARY KEY,
  "requestId" UUID NOT NULL REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "uploaderId" UUID NOT NULL,
  "kind" VARCHAR(20) NOT NULL CHECK ("kind" IN ('shipping','commercial','supporting')),
  "content" BYTEA,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "withdrawnAt" TIMESTAMP(3)
);
CREATE INDEX "LeopardCustomerDocument_requestId_createdAt_idx" ON "LeopardCustomerDocument"("requestId","createdAt");

CREATE TABLE "LeopardDocumentAudit" (
  "id" UUID PRIMARY KEY,
  "documentId" UUID NOT NULL REFERENCES "LeopardCustomerDocument"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "actorId" UUID NOT NULL,
  "action" VARCHAR(12) NOT NULL CHECK ("action" IN ('released','downloaded','withdrawn')),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "LeopardDocumentAudit_documentId_createdAt_idx" ON "LeopardDocumentAudit"("documentId","createdAt");

CREATE TABLE "LeopardMockOutbox" (
  "requestId" UUID NOT NULL REFERENCES "FreightRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "eventKey" VARCHAR(80) NOT NULL,
  "kind" VARCHAR(20) NOT NULL CHECK ("kind" IN ('customer','rfq','support')),
  "attemptCount" INTEGER NOT NULL DEFAULT 0,
  "attemptedBy" UUID,
  "deliveredAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("requestId","eventKey")
);
CREATE INDEX "LeopardMockOutbox_deliveredAt_createdAt_idx" ON "LeopardMockOutbox"("deliveredAt","createdAt");
