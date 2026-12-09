# QC-03B conditional acceptance and QC-09 verification

The owner conditionally accepted the QC-03B implementation. Final functional acceptance remains pending. Local evidence covers Flutter analysis, 206 Flutter tests, the release web build, backend type checking, eight database-independent checks, and bilingual visual replay. Replay uses recorded synthetic responses and supplies visual evidence only.

| Deferred check | QC-09 evidence required |
|---|---|
| Fresh isolated build and database | Build the functional image from the candidate source. Use a separate Compose project, fresh database, private credentials, and a loopback-only frontend. Apply every migration. Run the synthetic seed twice and check stable IDs and counts. |
| Complete backend regression | In a disposable regression database on loopback, apply migrations and reference seeding, then run the entire backend suite with the test database URL and local Mailpit. Keep the running functional database separate. |
| Search and directory | Verify exact linked HS and leading zeros, combined country/sector/activity/category filters, stable cursors, published field provenance, and exclusion of unpublished profiles and organizations with either importer role. Check product-linked results, counts, and direct profiles. |
| Buyer and supplier journeys | Verify comparison and eligible profile contact in both languages. Check guest denial, recipient acceptance and refusal, consent revocation, blocking, invalid organization and product scope, duplicate submissions, and M7 third-reply locking. Verify the targeted request stays in its authorized conversation. |
| Availability and isolation | Run the 200-request workload and capture p50, p95, max latency, error rate, readiness, and request IDs for unexpected responses. Check fresh startup and a controlled database outage in the disposable project. Confirm PostgreSQL, Mailpit and API lack public listeners and external delivery and payments remain disabled. |

Use the existing functional staging runbook during QC-09. The workload and live API checks are in `backend/test/qc09-directory-acceptance.cjs`. Run them once against fresh synthetic fixtures over a loopback or SSH forward. The script creates and blocks a synthetic conversation. Supply `QC09_API_BASE` and `QC09_FIXTURE_PASSWORD_FILE` through the private runner environment. Keep credentials outside Git and shell history. For another rehearsal, provision a fresh disposable project and retain previous volumes.

For the full backend suite, use the dedicated test database naming required by the M7 suite, such as `index_m7_test_qc09`. In the isolated test checkout, compile the backend, deploy migrations, seed reference data, and run `node --test --test-concurrency=1 test/*.test.cjs` from `backend`, with the disposable database connection supplied through the environment.

## Open incidents

- A combined-filter request returned HTTP 500. Request ID `5abc42a1-d221-4345-9eec-5df283686981`. A later success did not establish a root cause.
- Readiness returned HTTP 503 after the service had already become healthy. Request ID `7f0516cf-2154-46e6-8547-64a82350619d`. Startup 503 while the database or schema is unavailable is expected. A 503 after readiness is a loss of readiness and requires correlation with PostgreSQL and container events.
- Capture route template, elapsed time, Prisma and driver codes, PostgreSQL readiness and pool pressure, and container health events on recurrence. Report a failure even if a retry succeeds. The 200-request workload remains unexecuted.

Durable account-linked saves remain QC-06. Comprehensive synthetic datasets remain QC-07. Native screen-reader coverage and five-person usability acceptance remain QC-08. Contabo deployment and external isolation checks remain QC-09. Company logo management remains a future enhancement.

## QC-04 Community feed verification

In the same isolated acceptance cycle, page the public feed across posts with identical and different timestamps. Verify filter-scoped cursors, expired and withdrawn posts, and exclusion of primary and secondary importer organizations from product matches. Verify guest access, consent revocation, recipient approval, blocked contact, and the absence of external delivery. Exercise session-local save, follow-sector and hide controls in both languages and confirm these controls create no server writes or subscription changes.

Verify first contact from both commercial directions, including eligible organization selection, suspended or revoked organizations, and duplicate requests. Check that contact invitations and outcomes produce one generic in-app notice per transition without queuing provider delivery. Run publishing, report evidence, independent moderation and appeal regressions against the actual API. Keep staff actions on authorized backend routes.

## QC-05 Messages verification

V4 SOC-03 and M7 review covers authorization on both sides of legacy threads, protected history, localized message timestamps and fail-closed cursor recovery. The existing notification, disclosure and subscription boundaries remain in effect.

Exercise both participants in legacy chats after either acquires an importer role. Verify that the old unscoped thread is denied and the existing commercial first-contact workflow supplies the authorized route. Test expired cursors after block, withdrawal and entitlement change. Confirm retry returns only the currently authorized latest page. Recheck concurrent third replies, expiry and revocation, idempotent resend, and message reporting against the isolated service.

## QC-06 account saves verification

V4 §4 saved results now have an account-linked company and product path. Public visibility is checked when adding, listing, and reopening an item. Guest and sample saves remain session-local. Commercial relationship and disclosure data are absent from saved records.

Apply the saves migration to fresh and existing disposable databases. Test concurrent duplicate adds, the per-account limit, removal, session revocation, cross-account reads and writes, and a saved company becoming suspended, unpublished or importer-protected. Verify the same account can read its eligible saves after signing in on a second device. Run the HTTP tests with real `no-store` headers and check logout clears access.

## QC-07 functional fixture verification

V4 §5, §6 and UX-13 map all 35 stable catalog IDs to labelled synthetic directory fixtures spanning six markets and eight sectors. The importer category contains a protected negative case. Existing national and company trade-evidence fixtures remain separate. The shared scenario seed also supplies current, expired and withdrawn Community offers and an unsubmitted Leopard freight draft.

Verify the immutable functional marker, test environment and isolated database before seeding. Seed twice and compare IDs and counts, then run the expanded `verify-functional.cjs` smoke. Use a freshly provisioned fixture database for the active Community offer. Verify the freight draft remains owner-only and requires explicit consent and submission. Exercise catalog navigation, calculators, trade discovery, directory, Community, account saves, outreach and paywall paths with the isolated fixtures. Directory rows provide navigation and publication coverage for the 35 categories. Coverage for live tariffs, carrier rates, licenses, bank/payment flows and external notification providers depends on their existing owner and provider requirements.

## QC-08 live accessibility verification

Run the platform and participant checks in [QC-08 accessibility and usability acceptance](QC08_ACCESSIBILITY_ACCEPTANCE.md). Use the isolated API for the contact, subscription, and disclosure states. Keep automated widget evidence distinct from platform reader and study results.

## Community and follow extensions

Apply the two additive migrations to fresh and existing disposable databases. Confirm account isolation, duplicate follow/unfollow, suppression after an importer-role or publication change, and no notification enrollment through follows. Test public comment and reply paging, same-post parent checks, accepted depth, expiry and withdrawal, role and consent changes, and both directions of blocking. Run guest denial for writes, report evidence and moderator/appeal behavior, and inspect generic in-app comment notices and zero provider deliveries. See [the consolidated isolated runbook](CONTABO_QC09_RUNBOOK.md).

## Community attachments and verified reviews

Every case below is **NOT TESTED** against the live QC-09 stack. Keep the restricted staging project, networks, secrets and volumes separate.

| Area | Pending QC-09 acceptance |
| --- | --- |
| Migration and runtime | Migrate a fresh database and a copy of the prior functional baseline. Verify the private attachment tables, audit event table, review foreign keys and duplicate constraint. Build the Alpine images and verify sharp loads under the API container's non-root UID. Exercise the 11 MiB scoped proxy route. |
| Scanner and validation | Start with scanning disabled and require HTTP 503 for otherwise eligible files. Connect an isolated ClamAV-compatible scanner on the scanner network and test clean, refused, unavailable and timeout outcomes with safe synthetic scanner fixtures. Test JPEG, PNG and WebP metadata removal, file-size boundaries, MIME/signature mismatch, macro-enabled OOXML, ZIP masquerading, malformed documents and active PDF features. |
| Storage and authorization | Confirm stored bytes are encrypted, staff access requires fresh MFA, and prospective moderators cannot review their own or affiliated submissions. Confirm public images remain pending until staff previews and approves them. Verify short-lived tickets reject tampering, expiry, replay by another account, revoked consent, post withdrawal, blocking and moderation changes. Confirm restricted binaries and download tickets stay out of logs and caches. |
| Private conversations and M7 | Exercise guest, participant, outsider, blocked peer and changed conversation epoch. Test both sides of primary and secondary importer and importer-linked threads before and after subscription, disclosure approval, expiry and revocation. Require no attachment access on all importer-linked threads. Check message and notification previews never contain attachment data or importer identity. |
| Retention and removal | Test 180-day private expiration, published post lifetime, uploader removal, moderation hide/appeal, and scheduled cleanup. Verify withheld and expired content cannot be downloaded while a legal hold is active. Release a hold and verify the next job clears encrypted content. Confirm restores enforce tombstones and retention before opening access. Record the approved WAL and backup lifecycle and document any delayed physical erasure. |
| Verified Quote Interaction | From a recorded test RFQ, verify buyer owner/admin eligibility, exactly one eligible company per quoted provider organization, distinct buyer/provider, guest and unrelated tenant denial, both directions of blocking, invalid ratings, concurrent duplicate submissions by two organization members, and suppression after company or consent changes. Verify public payloads contain only the report identifier and ratings, with no quote, account, importer, buyer organization or timestamp details. Review notices must expose no identifying correlation. |
| Verified Service Experience | Verify the category is shown as unavailable and has no write path. A quote, accepted request, or closed RFQ must never qualify as completed-service evidence. |
| Reporting and usability | Report attachments and reviews. Verify independent moderator/appeal outcomes, cumulative restrictions, generic in-app notices and no external delivery. Exercise bilingual mobile and web upload/download, accessibility, authorized native save pickers, errors and retry. |

## L01 customer operations and mock Zoho

**NOT TESTED on Contabo.** Apply the additive L01 migration to fresh and restored functional databases. Verify the Feed Hub directions, RFQ history, customer-scoped shipment and approved quote projections, scanned private PDF access, request-linked support, staff MFA and audit, mock outbox retries and deduplication, M7 and cross-tenant denial, plus zero external synchronization. Follow the [L01 runbook section](CONTABO_QC09_RUNBOOK.md#l01-leopard-and-mock-zoho-acceptance).
