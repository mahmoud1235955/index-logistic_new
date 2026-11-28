-- CreateEnum
CREATE TYPE "CalculatorKind" AS ENUM ('vehicleEligibility', 'vehicleCustoms', 'customs', 'freight', 'dangerousGoods', 'coldChain', 'cbam');

-- CreateTable
CREATE TABLE "CalculatorRule" (
    "id" UUID NOT NULL,
    "kind" "CalculatorKind" NOT NULL,
    "scopeHash" CHAR(64) NOT NULL,
    "scope" JSONB NOT NULL,
    "version" VARCHAR(48) NOT NULL,
    "effectiveFrom" DATE NOT NULL,
    "effectiveThrough" DATE NOT NULL,
    "sourceTitle" VARCHAR(180) NOT NULL,
    "sourceUrl" VARCHAR(550) NOT NULL,
    "sourceEdition" VARCHAR(80) NOT NULL,
    "accessedAt" TIMESTAMP(3) NOT NULL,
    "rightsReference" VARCHAR(180) NOT NULL,
    "verifiedBy" UUID,
    "verifiedAt" TIMESTAMP(3),
    "revokedAt" TIMESTAMP(3),
    "data" JSONB NOT NULL,

    CONSTRAINT "CalculatorRule_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "CalculatorRule_kind_scopeHash_effectiveFrom_effectiveThroug_idx" ON "CalculatorRule"("kind", "scopeHash", "effectiveFrom", "effectiveThrough");

-- CreateIndex
CREATE UNIQUE INDEX "CalculatorRule_kind_scopeHash_version_key" ON "CalculatorRule"("kind", "scopeHash", "version");

ALTER TABLE "CalculatorRule" ADD CONSTRAINT "CalculatorRule_verifiedBy_fkey" FOREIGN KEY ("verifiedBy") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CalculatorRule" ADD CONSTRAINT "calculator_rule_dates"
    CHECK ("effectiveFrom" <= "effectiveThrough" AND
      (("verifiedAt" IS NULL AND "verifiedBy" IS NULL) OR ("verifiedBy" IS NOT NULL AND "verifiedAt" IS NOT NULL AND "verifiedAt" >= "accessedAt")) AND
      ("revokedAt" IS NULL OR ("verifiedAt" IS NOT NULL AND "revokedAt" >= "verifiedAt")) AND
      "scopeHash" ~ '^[0-9a-f]{64}$' AND jsonb_typeof(scope) = 'object' AND jsonb_typeof(data) = 'object');

CREATE FUNCTION protect_verified_calculator_rules() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD."verifiedAt" IS NOT NULL THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Verified calculator rules are retained';
    END IF;
    IF (to_jsonb(NEW) - 'revokedAt') IS DISTINCT FROM (to_jsonb(OLD) - 'revokedAt')
      OR (OLD."revokedAt" IS NOT NULL AND NEW."revokedAt" IS DISTINCT FROM OLD."revokedAt") THEN
      RAISE EXCEPTION 'Verified calculator rules are immutable';
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER calculator_rules_immutable BEFORE UPDATE OR DELETE ON "CalculatorRule"
    FOR EACH ROW EXECUTE FUNCTION protect_verified_calculator_rules();
