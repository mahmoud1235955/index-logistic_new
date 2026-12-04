ALTER TABLE "NotificationPreference"
  ADD COLUMN opportunities BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN "opportunityCountry" CHAR(2),
  ADD COLUMN "opportunitySector" VARCHAR(6),
  ADD COLUMN language CHAR(2) NOT NULL DEFAULT 'en' CHECK (language IN ('en', 'ar')),
  ADD CONSTRAINT "opportunity_requires_filters" CHECK (NOT opportunities OR "opportunityCountry" IS NOT NULL OR "opportunitySector" IS NOT NULL);

CREATE TABLE "NotificationTemplate" (
  kind "NotificationKind" PRIMARY KEY, "titleEn" VARCHAR(80) NOT NULL, "bodyEn" VARCHAR(200) NOT NULL,
  "titleAr" VARCHAR(80) NOT NULL, "bodyAr" VARCHAR(200) NOT NULL, revision INTEGER NOT NULL DEFAULT 1
);
CREATE TABLE "NotificationTemplateAudit" (
  kind "NotificationKind" NOT NULL REFERENCES "NotificationTemplate"(kind) ON DELETE RESTRICT ON UPDATE CASCADE,
  revision INTEGER NOT NULL, "actorId" UUID NOT NULL, content JSONB NOT NULL, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (kind, revision)
);
