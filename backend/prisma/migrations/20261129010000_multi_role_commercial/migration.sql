ALTER TABLE "CommercialProfile" ADD COLUMN "secondaryRole" "CommercialRole";
ALTER TABLE "CommercialProfile" ADD CONSTRAINT "commercial_roles_distinct"
  CHECK ("secondaryRole" IS NULL OR "secondaryRole" <> role);
DROP INDEX "MemberContact_firstId_secondId_key";
CREATE UNIQUE INDEX "MemberContact_legacy_participants_key" ON "MemberContact" ("firstId", "secondId")
  WHERE "commercialPairId" IS NULL;
CREATE UNIQUE INDEX "MemberContact_firstId_secondId_commercialPairId_importerUser_key"
  ON "MemberContact" ("firstId", "secondId", "commercialPairId", "importerUserId");
