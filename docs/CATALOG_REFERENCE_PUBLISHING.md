# Catalog reference publishing

Use the [reference import template](templates/catalog-reference.csv) for UTF-8 CSV or copy its header into the first worksheet of an XLSX file. Use text cells for identifiers, dates in `YYYY-MM-DD` form and the values `true` or `false`. Include the English and Arabic text, the source title, an HTTPS URL without query parameters or embedded credentials, a rights or permission reference, the source access date and the inclusive effective dates. Use a stable lowercase slug and a separate edition for each revision.

Enter scope as a JSON object, such as `{"country":"eg","service":"clearance"}`. Use the same values offered by the corresponding service filters. CAT-19 requires both country and service. Keep private company, shipment and contact identifiers out of every field. For Academy content, use links with documented permission and public summaries suitable for both languages.

1. A directory reviewer sends the file as a multipart `file` field to `POST /api/v1/catalog/references/imports/preview`. Resolve row errors before applying.
2. Submit the same file to `POST /api/v1/catalog/references/imports/apply`. Whole-file validation applies again. Successful imports create drafts.
3. A different reviewer finds the draft through `GET /api/v1/catalog/references/review` and records an `approved` or `rejected` decision through `POST /api/v1/catalog/references/{id}/review`. A reviewer can later record `retired` for an approved record. Scope, accuracy, dates and permission should be verified against the original source before approval.
4. Check the corresponding service with a supported scope and confirm it shows the correct edition, dates and source. Check unmatched and expired scopes as well. To replace an edition, use adjacent effective windows or retire the previous edition before approving the replacement.

Use synthetic fixtures in functional staging. Publishing genuine commercial or regulatory records requires authorized material and independent review. The current import and review endpoints are enabled outside production environments. Production authoring remains gated.

CAT-15 entries use `scope.date` for the event date in `YYYY-MM-DD` format. Set the publication effective window separately. CAT-20 requires `scope.country` as a two-letter jurisdiction code and exact `scope.product` and `scope.service` values. The Advisor only serves current, independently approved, non-synthetic references for that scope.

## Calculator rules

Use the [calculator rule template](templates/calculator-rule.csv) for CAT-03, CAT-27, CAT-30, CAT-31 and CAT-34. Supply the applicable rule kind, market or route scope, rule values and source metadata. The `scope` and `data` text cells contain JSON objects validated against the same schemas used by the calculator. Preview reports row numbers and validation fields. Apply writes valid files as drafts only.

Use the corresponding endpoints under `/api/v1/calculators/rules`. An independent reviewer records `approve` or `reject` on a draft and may `revoke` a published rule. Reject and revoke both exclude the record from calculation and the draft queue. A new edition needs its own version and a nonoverlapping effective window for the same scope.
