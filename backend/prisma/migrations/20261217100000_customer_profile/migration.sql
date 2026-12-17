ALTER TABLE "User"
  ADD COLUMN "accountKind" VARCHAR(12),
  ADD COLUMN "profileCountryCode" VARCHAR(2),
  ADD COLUMN "jobTitle" VARCHAR(120),
  ADD COLUMN "businessActivity" VARCHAR(300),
  ADD COLUMN "businessSectorIds" TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  ADD CONSTRAINT "User_accountKind_check" CHECK ("accountKind" IN ('individual','business'));
