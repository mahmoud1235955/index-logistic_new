# QC-09 remaining MVP acceptance

Functional staging runs L01 revision `be7bbba408b3947964be2c1c87e96b8a9353396a`. Keep this checklist with the evidence for that revision. The restricted stack is outside this test scope.

## Start from Windows

Run the tunnel and keep the window open:

```cmd
ssh -NT -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=yes -L 18081:127.0.0.1:18766 indexadmin@77.216.185.183
```

Open `http://127.0.0.1:18081/`. Use guest mode for public browser cases. For signed-in and destructive test cases, use disposable synthetic users and a separate functional Compose project. Keep fixture credentials outside evidence and Git.

## Use the acceptance matrix

Copy the packaged CSV to an evidence file and update each row. Run every catalog case from the deployed UI, recording the route, test inputs, expected state, actual state, status, and an evidence reference. A fixture or an open card alone does not pass a workflow. Record the expected unavailable state for gated features. Keep true licensed or provider operations blocked if missing. Run baseline catalog coverage on desktop, then representative forms and navigation in English and Arabic at mobile, tablet, and desktop widths. Record native accessibility and device evidence separately. Do not mark a case passed from an API response alone.

Existing results to retain are Stages 1–5, 48/48 backend regression, 5/5 focused freight regression, authenticated Directory/M7 and Leopard workflows, and the 200-request workload with zero unexpected outcomes. The final authenticated unit was `index-qc09-stage6-auth-1796826403.service`. The earlier 500 and 503 incidents were not reproduced. Review retained request-ID and database diagnostics before closing those incidents.

## Scanner-backed lifecycle

Run this pass on a fresh disposable functional project, with separate volumes, secrets, and networks. Preserve both existing staging stacks and their backups. Use the packaged scanner override with the existing functional Compose file. Its required inputs are a locally available digest-pinned ClamAV image, current verified offline signature files, an unprivileged numeric scanner UID/GID matching the image, and a disposable project directory. Do not mount the scanner into either existing stack. The scanner has no published port and uses a dedicated internal network. Directly launching clamd avoids FreshClam startup and update traffic. Record engine/signature versions, scanner readiness, and resource use before proceeding. [ClamAV Docker operation](https://docs.clamav.net/manual/Installing/Docker.html) · [Signature management](https://docs.clamav.net/manual/Usage/SignatureManagement.html)

In that disposable project, run the following:

1. Confirm scanning fails closed with the scanner unavailable. Start clamd on the internal scanner network and verify INSTREAM clean and rejected responses using harmless synthetic files and the standard antivirus test fixture. Confirm invalid signatures, media mismatches, oversized files and disallowed document types are denied.
2. Upload a synthetic Community image. Verify removal of unnecessary metadata, pending publication until independent staff approval, eligible guest visibility, and denial after hiding, blocking, consent changes, withdrawal, or ticket expiry.
3. In an authorized non-importer private thread, upload and download a supported fixture. Verify encrypted storage, viewer-bound short-lived access, no cache, denial for another account and both sides of an importer-linked thread, and denial after revocation. Verify expiration at 180 days and purge after the hold is released using only disposable records. Examine backups/WAL handling separately.
4. Using a synthetic Leopard RFQ and explicitly allowed reviewer with fresh MFA, release a clean PDF. Verify customer-only download, authenticated staff publication, encrypted storage, audit entries for release/download/withdrawal, and denial after withdrawal. Check the cross-tenant and scanner-rejection cases.
5. Record every result, clean up only disposable resources, confirm both existing readiness endpoints, and preserve logs without tokens, passwords, or document content.

## Release gate

**Mandatory for the current MVP:** Complete browser acceptance for all 35 services at their approved functional or gated scope. Close the scanner and document controls if document workflows are in the release. Complete the required device/accessibility acceptance, production authentication and operational security checks, production backup/restore sign-off, and incident disposition. Obtain owner release approval.

**May follow MVP with the relevant gates disabled:** Live Zoho/n8n transfer, payment provider activation, external notifications, carrier and licensed data integrations, deeper analytics, and approval of additional regulated data or commercial operations. A release that includes one of these capabilities must clear its prerequisites before enabling it. Keep live integrations and public deployment disabled pending approval.
