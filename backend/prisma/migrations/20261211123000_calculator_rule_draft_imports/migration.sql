ALTER TABLE "CalculatorRule"
  ADD COLUMN "submittedBy" UUID,
  ADD COLUMN "synthetic" BOOLEAN NOT NULL DEFAULT false,
  ADD CONSTRAINT "CalculatorRule_submittedBy_fkey"
    FOREIGN KEY ("submittedBy") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT "calculator_rule_independent_review"
    CHECK ("submittedBy" IS NULL OR "verifiedBy" IS NULL OR "verifiedBy" <> "submittedBy");
