# Global Trade Explorer — Approved Implementation Specification

Continue the existing implementation using the following complete requirements.

## 1. Main Entry Points

Add two prominent buttons to the Home screen and relevant directory pages:

- Import by Country — الاستيراد حسب الدولة
- Export by Country — التصدير حسب الدولة

Integrate these entry points with CAT-01 and CAT-02 without increasing the existing 35 catalog categories.

## 2. Country Selection

Both buttons must navigate to a dedicated country selection page containing:

- All supported countries.
- Country flags and ISO codes.
- Arabic and English country names.
- Search and regional filters.

Preserve the selected import/export direction throughout navigation.

## 3. Import by Country

When the user selects a country, display:

- All available verified products imported by that country.
- Products organized under the existing eight major sectors.
- Product names and HS codes.
- Countries exporting each product to the selected country.
- Importer companies in the selected country.
- Exporter companies in the corresponding partner countries.
- Verified trade values, quantities, reporting periods and sources when available.

Example navigation:

Import → Egypt → Soybean Meal → Brazil → Egyptian importers and Brazilian exporters.

## 4. Export by Country

When the user selects a country, display:

- All available verified products exported by that country.
- Products organized under the existing eight major sectors.
- Product names and HS codes.
- Countries importing each product from the selected country.
- Exporter companies in the selected country.
- Importer companies in the corresponding partner countries.
- Verified trade values, quantities, reporting periods and sources when available.

Example navigation:

Export → Egypt → Grapes → Germany → Egyptian exporters and German importers.

These examples illustrate navigation only and must not be inserted as verified trade records.

## 5. Country Dashboard

Provide three connected tabs:

- Products — المنتجات
- Trading Partners — الدول الشريكة
- Companies — الشركات

Include filters for sector, product, HS code, partner country, reporting year, company activity and verification status.

Users must be able to navigate between products, countries and relevant companies without losing their selected filters.

## 6. Database and Backend

Reuse existing PostgreSQL, Prisma, NestJS, company, country, product, sector, HS code and trade-evidence models.

Extend existing models only when necessary.

Support origin, destination, reporting country, trade direction, product, HS revision, trade value, currency, quantity, measurement unit, reporting period, source, verification status and review date.

Keep national aggregate trade statistics separate from company-level trade evidence.

Never infer company trading relationships from national statistics. Clearly distinguish verified trading companies from potential buyers and suppliers.

Implement indexed queries, server-side filtering and pagination suitable for large datasets.

## 7. M7 Subscription and Privacy

Preserve all approved M7 rules:

- USD 10 monthly supplier subscription.
- Importer identity and contact details protected before subscription.
- First two qualifying importer replies readable.
- Third reply immediately locks eligible conversations.
- Active subscription unlocks all eligible conversations and independently approved importer disclosures.
- Expiration, refund or revocation reapplies restrictions.

Enforce privacy on the server across every new endpoint, search result, profile, export, notification and cache.

Never transmit unauthorized protected values to the client.

## 8. Admin and Data Import

Extend existing CSV/XLSX administration tools to support country-product-partner trade records and company-level trade evidence.

Include column mapping, validation, duplicate detection, source attribution, independent review and controlled publication.

Prepare for future authorized data sources, including UN Comtrade, official customs statistics and licensed trade databases.

Do not fabricate trade records, companies, contact details or verification badges.

Display appropriate empty states until verified data is imported.

## 9. UI/UX

Preserve Flutter, Cubit, Clean Architecture, reusable custom widgets and existing branding.

Support Arabic and English, RTL/LTR, mobile, tablet and desktop layouts.

Include loading, empty, offline and error states.

## 10. Acceptance Tests

Test import/export direction accuracy, country selection, product and HS search, partner-country filters, company role mapping, trade-evidence accuracy, M7 privacy enforcement, pagination and responsive layouts.

Use synthetic test data only.

Preserve the completed M7 implementation and existing production safety gates.

Save this specification in docs/GLOBAL_TRADE_EXPLORER_SPEC.md for future reference.

Complete implementation and focused testing without repeating unnecessary full-project audits.

Do not push to GitHub or deploy to Contabo without explicit approval.

Return a concise report containing implemented features, migrations, test results, commit status and remaining blockers.
