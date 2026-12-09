ALTER TABLE "SavedDirectoryItem"
  DROP CONSTRAINT "SavedDirectoryItem_kind_check",
  ADD CONSTRAINT "SavedDirectoryItem_kind_check" CHECK ("kind" IN ('company', 'product', 'follow'));
