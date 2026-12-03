# Local reference imports

1. Choose the CSV or single-sheet XLSX template. Keep its headers and add up to 200 rows per 1 MiB file. Save CSV as UTF-8. Use real, approved source references and material that you have permission to import.
2. Fill both language names. Use lowercase hyphenated product slugs. Separate aliases and sector IDs with `|` and use V4 sector IDs `SEC-01` through `SEC-08`. Aliases and sectors may be blank.
3. Use existing alpha-2 country codes, an HS system and edition, and `YYYY-MM-DD` effective dates. The end date may be blank. Enter the HS code as plain text with its leading zeros, using an even number of digits between 2 and 12. In XLSX, keep the code column formatted as Text, especially when pasting data. If preparing CSV in a spreadsheet, import the code column as Text before editing. The importer rejects numeric Excel code cells and cannot recover zeros already removed from a CSV.
4. Start the local backend and open Swagger at `http://127.0.0.1:3000/docs` (adjust the port if configured). Authorize with an existing directory reviewer bearer token. Under **Directory reference management**, use `POST /api/v1/directory/reference/imports/{kind}/{mode}` and attach the file.
5. Use `preview` first. Review the row-numbered errors. Submit the same file with `apply` once preview is clean. Each apply validates again and writes the whole file only if all rows pass. Existing keys are reported as duplicates and preserved.
6. Apply `products` and `hs-codes` before `classifications`. Classifications resolve the exact product slug and HS key (system, edition, country, code, and start date).

Product and HS rows start unpublished. Classifications start unconfirmed. Existing review controls remain responsible for confirmation and publication. The import endpoint is local-only and disabled in production.
