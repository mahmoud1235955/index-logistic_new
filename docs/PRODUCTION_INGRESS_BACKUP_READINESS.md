# Production ingress and backup activation

The owner reported B2_RESTIC_REHEARSAL_PASS for snapshot 97965304 at index-logistics-prod-backup/restic/. The Recovery key verified zero integrity errors and restored 32 migrations, 35 categories and one synthetic fixture. Retain this snapshot as acceptance evidence.

## Automated backups

The inactive files in [production-prep](../backend/deploy/production-prep) define a daily encrypted PostgreSQL backup at 02:15 UTC and a separate weekly retention timer. The backup checks a complete custom-format dump before uploading a tagged Restic snapshot. Proposed retention is seven daily, four weekly and six monthly snapshots. The retention selector covers only the production host and tag so the rehearsal snapshot stays outside that policy. Run only the retention plan first. [Restic retention](https://restic.readthedocs.io/en/stable/060_forget.html)

Create the dedicated system account index-backup. In /etc/index-logistics/backup/pg_service.conf, configure service index_logistics_production with the approved private database host, port, database name and dedicated backup user. Set EXPECTED_PRODUCTION_DB in /etc/index-logistics/backup/settings.env. Verify the role can read all in-scope tables and sequences, including required RLS-protected data. If PostgreSQL is on an internal container network, provide a scoped route from the backup runner before activation.

Store root-controlled credential source files under /etc/index-logistics/backup/credentials with directory mode 0700 and file mode 0400. The backup service uses writer-id, writer-key, repository-password and pgpass. The retention service uses separate retention-id and retention-key files. The recovery vault holds the Recovery key and a separate repository password copy. Escrow the application encryption key separately. The alert service reads alert-webhook from the credential directory and sends a generic JSON text message to the approved private HTTPS destination. Pair the failure webhook with an off-host missed-backup check so a VPS outage is detectable.

After approval, install the shell and Python runners under /usr/local/libexec as index-logistics-backup and index-logistics-backup-alert, respectively. Install the systemd units under /etc/systemd/system. Test delivery with one controlled failure. The daily timer requires a separate schedule.approved file under /etc/index-logistics/backup and explicit timer enablement. The weekly timer requires retention.approved and separate enablement after dry-run review. Verify the first production snapshot with the Recovery key in isolation and record migration IDs, representative counts, application-key recovery and elapsed restore time. [Systemd timer details](https://www.freedesktop.org/software/systemd/man/latest/systemd.timer.html)

## HTTPS and DNS

The inactive Nginx draft serves the Flutter app and same-origin API at index.leopard.my.id, and the API prefix at api.index.leopard.my.id. The proposed upstream is 127.0.0.1:18880 and the web root is /srv/index-logistics-production/web. Confirm the actual production loopback port and deployable web artifact before installing the proxy. The forwarded client identity is overwritten at the ingress. Set INDEX_TRUSTED_PROXY_IP only to the peer observed directly by the production API.

Install the log format and virtual host drafts under /etc/nginx/conf.d and the shared proxy file at /etc/nginx/snippets/index-logistics-proxy.conf after authorization. The certificate paths assume one certificate with both names and certificate name index.leopard.my.id. To issue before cutover, use the approved DNS-01 automation or challenge delegation. The zone-relative challenge names are _acme-challenge.index and _acme-challenge.api.index. Confirm renewal. [ACME DNS-01](https://letsencrypt.org/docs/challenge-types/#dns-01-challenge)

Validate with nginx -t and use curl --resolve against the approved IP before publishing web or API records. Verify the two certificate names, HTTPS redirects, same-origin session behavior, API readiness and public/private isolation. Verify that the API hostname returns 404 outside /api/v1/. Keep production email disabled until separate acceptance.

| Cutover record | Zone-relative name | Value | TTL |
| --- | --- | --- | --- |
| A | index | 77.216.185.183 | 300 |
| A | api.index | 77.216.185.183 | 300 |

Add AAAA only if IPv6 is configured and verified. Preserve apex and www DNS, Vercel bindings and the verified Resend records. The rollback changes only the two new routing records.

## Owner actions

- Approve the production ingress installation or designate another TLS edge. Confirm the web artifact, API listener, and ACME DNS operator or automation.
- Provide the backup-role connection and credential references through the vault. Approve retention, recovery targets, key custody, alert destination, and separate scheduler and pruning activation.
- Approve the cutover window after release gates pass. Live transactional email acceptance and independent publication remain separate gates.

## Approved preparation handoff

The release candidate is the previously smoke-tested production web build from baseline 0f814049495f703a8c944817c74a488baaa17101. The web sources match that commit. The staging kit verifies every web asset before and after copying. Contabo is Ubuntu 24.04.5 and the proposed API address 127.0.0.1:18880 is free. There is no production API listener to verify yet. Keep the virtual host inactive until the intended release API responds at that address.

The approved installation helper masks nginx.service and certbot.timer before package installation. It stages the web files and inactive backup and reverse-proxy templates. The helper leaves ports 80 and 443 closed. Issue the two-name certificate separately with Certbot certonly in DNS-01 mode. Manual DNS issuance needs an automated challenge method for unattended renewal.

In Hostinger, open Domains, select leopard.my.id, then DNS / Nameservers and DNS records. Add TXT rows only for the Certbot prompts. The zone-relative names are _acme-challenge.index and _acme-challenge.api.index. Copy each challenge value exactly and confirm it on the authoritative nameservers before continuing Certbot. Leave existing apex, www, Vercel and notify.index records in place. The A records remain a separate, approved cutover after direct HTTPS and application checks. [Hostinger DNS zone editor](https://www.hostinger.com/support/how-to-use-hostingers-dns-zone-editor/)

## Direct HTTPS acceptance and public activation

The owner confirmed INDEX_DIRECT_HTTPS_PASS for revision 0f814049495f703a8c944817c74a488baaa17101. The certificate was issued, Nginx validation passed and both hostname readiness requests reported the database up on the loopback edge.

The staged public activation bundle verifies the two approved A records, learns the actual Docker ingress peer for proxy trust, and keeps the two public vhosts on the approved IPv4 only. It verifies public hostname readiness and keeps the accepted loopback edge available. The production email flag remains off. It configures hostname-scoped Certbot HTTP-01 renewal with the existing challenge webroot and enables a dedicated renewal timer after reconfiguration succeeds.

The daily backup uses the existing PostgreSQL 17 image on the production private network and a generated read-only database role. The key prompts are hidden. The production Writer uploads a tagged encrypted dump to the existing Restic repository. A private webhook receives the delivery test and failure notifications from the backup, monitor and renewal units. Public HTTPS monitoring runs every five minutes. The activation excludes pruning and the Recovery key stays in separate custody.
