# Final launch acceptance

## Current release candidate

The minimum release scope is the approved directory and only the commercial and reference workflows with accepted evidence. Use the normal production Flutter release with `INDEX_FUNCTIONAL_TEST=false` and `INDEX_TRADE_EXPLORER=false`. The existing backend gate keeps Trade Explorer unavailable in normal production. The local Flutter candidate uses the same repository availability gate for the Leopard Feed Hub link. Functional staging retains its existing feature configuration. Keep document uploads excluded from the initial release unless the full scanner and quarantine lifecycle passes. This release is **NO-GO** while the gates below are open.

## Owner actions

| Gate | Owner input or decision | Verification after authorization |
| --- | --- | --- |
| Scope | Approve temporary Feed Hub and Trade Explorer deferral, and either exclude document uploads or approve scanner setup. Confirm target devices and the list of launch workflows. | Build the signed-off release scope and verify guest navigation and direct API behavior. |
| Domain and HTTPS | Supply the production hostname, DNS zone access or a DNS operator, and certificate renewal ownership. | Point only the approved A/AAAA records to production ingress. Use the appropriate ACME challenge, verify certificate chain, renewal, HTTP redirect, security headers, cookie flags and internal-only database, private review and functional staging routes. [ACME challenge types](https://letsencrypt.org/docs/challenge-types/) |
| Transactional email | Approve the verified sender, HTTPS relay, delivery domain and test mailboxes. Provide the token through the approved secret channel. | Verify SPF, DKIM and DMARC alignment, controlled mailbox delivery and public authentication protections. [Email sender requirements](https://support.google.com/mail/answer/81126) |
| Recovery | Confirm encrypted off-host storage, retention, recovery objectives, access and key custody. Assign a separate recovery custodian. | Exercise backup, restore and separate key recovery in an isolated production-equivalent environment. Record archive checksum, migration status, row counts, application readiness and recovery time. [CISA recovery guidance](https://www.cisa.gov/sites/default/files/2025-03/StopRansomware-Guide%20508.pdf#page=5) |
| Release authority | Appoint independent MFA-enabled reviewers and approve only documented reuse rights. Resolve or formally disposition the two staging incidents. | Review approval audit trail and confirm zero leakage. Record the owner release decision after all mandatory gates pass. |

## Independent reviewer checklist

1. Confirm jurisdiction code and bilingual country names using UN M49. Egypt EG is the first candidate. Enable only approved launch jurisdictions. [UN M49](https://unstats.un.org/unsd/methodology/m49/overview/)
2. Review the existing SEC-01 alfalfa, maize and soybean meal drafts for identity, aliases, source and scope. Product identity review does not establish a company relationship or trade route. [Alfalfa](https://www.feedipedia.org/node/275) · [Maize](https://www.feedipedia.org/node/556) · [Soybean meal](https://www.feedipedia.org/node/674)
3. For any HS reference in scope, confirm jurisdiction, nomenclature, edition, exact code, effective dates, source and product linkage. No verified HS candidate is recorded for the three Feed Hub drafts.
4. For each company candidate, verify legal identity, jurisdiction, source date, listing fields, categories, and reuse terms that cover proposed public fields. Confirm commercial role and active organization profile where required by the existing batch approval workflow. Keep evidence for importer classification private and confirm the protected projection.
5. Use the existing MFA-authenticated rights and publication workflows. Exclude import creator, applier, classification actor and source-rights actor where the current approval guards require separation. Review full batch coverage before rights clearance. No company is currently confirmed eligible for publication from the 144 classified drafts.

## Directory acceptance procedure

Use a reviewed public supplier plus a separate protected importer and unpublished company on the intended release environment. Record only fixture IDs, statuses and redacted results. From a guest and an unrelated authenticated organization, verify that public listing detail and directory search contain the eligible supplier. Verify inclusive and exclusive matching by company name, country, category, sector, and published product ID separately, then in combination. Compare response IDs, even when results paginate. Verify both draft and protected importer details return 404 and neither identity is present in browse results, rendered cards, search, filters or nested organization/contact data. Where the authorized protected workflow exposes a redacted card, require the protected projection with no identification. Repeat only the checks affected by approval or release changes. For the deferred scope, require the production UI to omit Trade Explorer and Feed Hub entry points and the Trade Explorer API to remain unavailable.

## Physical accessibility and scanner acceptance

On Android with TalkBack, iOS with VoiceOver, and release-target desktop with keyboard and screen reader, use a synthetic account to traverse onboarding, catalog, directory search, form errors, consent, and logout in English and Arabic. Record hardware, OS, browser, assistive technology, input method and build. Require useful accessible names, logical focus order, announcements for validation and empty states, modal focus return, no keyboard traps, and readable 200% text. Carry forward prior responsive automation.

The earlier isolated ClamAV check accepted a clean synthetic file and detected EICAR. If uploads are in scope, repeat only the release-environment lifecycle with current signatures. Require encrypted quarantine, no access during pending, infected or scanner-unavailable outcomes, authorized release only after the clean verdict and required review, and retention and withdrawal enforcement. The current production evidence route is gated and the production Compose profile has no scanner.

## Retained incidents and session checkpoint

The combined-filter 500 (`5abc42a1-d221-4345-9eec-5df283686981`) and post-readiness 503 (`7f0516cf-2154-46e6-8547-64a82350619d`) had no exact matches in retained Docker journal or current functional API logs. The workspace evidence reproduces the recorded IDs and later successful QC-09 workload, and contains no new root-cause diagnostics. Keep the incidents open pending archived evidence or formal disposition. On recurrence, capture the relevant request ID, sanitized query dimensions, database error code, container health transition and timestamps before replacement.

Preserve the original seven-day observation. The December 19 pre-expiry and post-expiry checks surround the expected expiry at 14:39:26 UTC (16:39:26 Cairo). Accept only the original session chain with pre-expiry refresh and profile HTTP 200, then post-expiry refresh HTTP 401, cookie removal and no authenticated profile.

## Recorded results

- Flutter analysis found no issues in the Leopard workspace and all five existing Trade Explorer and Forage widget tests passed. The production web build passed. A local Edge smoke check against a stub API verified the home Trade Explorer controls and Leopard Feed Hub link are absent, while Leopard freight controls remain visible.
- Deployed Flutter Events rejected 2026-02-30. Deployed Advisor displayed the required jurisdiction, product and service guidance on empty submission.
- The live private dataset previously returned zero public rows for directory browse, name search, sampled category and sector filters, products and Trade Explorer countries. Egypt's alfalfa export company request returned 404 while the country was unpublished. Positive visibility and eligible-record privacy checks remain pending.
- The production email candidate passed two targeted local tests with a simulated HTTPS relay and an in-memory database substitute. Coverage includes opt-in, invalid configuration, registration, one-time verification and reset, expired challenges, session revocation, equal service acknowledgements, and per-IP limit enforcement. Live HTTP response timing and relay behavior remain open. The known-recipient path waits for delivery, so equivalent response bodies alone do not establish timing-based anti-enumeration.
