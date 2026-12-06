# Index Logistics B1

Local NestJS modular monolith with Health, Identity, Taxonomy, and Directory modules. The B3 migration seeds CAT-01–CAT-35 and SEC-01–SEC-08. The directory starts without companies, trade evidence, countries, products, or HS records.

Use Node.js 22.12+ or 24 and a running Docker Engine with Compose. From `backend/`, copy `.env.example` to `.env`. Set `POSTGRES_PASSWORD` to a unique local password (hex is convenient) and set `DATABASE_URL` in the form `postgresql://index_logistics:<url-encoded-password>@127.0.0.1:5432/index_logistics`. Keep `.env` out of Git.

```sh
npm ci
docker compose up -d --wait
npm run db:migrate
npm run db:status
npm run build
npm start
```

- Live check at http://127.0.0.1:3000/api/v1/health/live
- Database and schema readiness at http://127.0.0.1:3000/api/v1/health/ready
- Published categories at http://127.0.0.1:3000/api/v1/catalog/categories with optional `limit` and `after` query parameters and Arabic or English via `Accept-Language`
- Development Swagger at http://127.0.0.1:3000/docs

`docker compose down` stops the services and retains the database volume. All services bind to IPv4 loopback.

## Local accounts

Use test email addresses and retrieve verification and reset codes from [Mailpit](http://127.0.0.1:8025). The API saves messages through Mailpit’s loopback send endpoint. Each code is single-use. The development browser origin defaults to `http://127.0.0.1:8765`.

From the Flutter root, run `flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8765`. The app uses the local API on port 3000 by default. Set `--dart-define=INDEX_API_URL=http://127.0.0.1:3000/api/v1/` to override the development address. Flutter keeps session tokens in memory for the current run.

Run `npm test` in `backend/` after building and applying migrations with PostgreSQL and Mailpit running. The integration tests use local API ports 3102–3104 and disposable records.

Public browsing uses `/api/v1/catalog` and `/api/v1/directory`. Organization owners and admins manage drafts under `/api/v1/organizations/{id}/directory`. In the local database, a trusted operator can set `User.directoryReviewer` for an existing verified account. That role manages reference records and reviews company revisions under `/api/v1/directory/reference` and `/api/v1/directory/review`. Use public-safe provenance labels and review references. Private source references and trade evidence stay out of the public API.

Company data import is available under the Flutter administration menu. Use UTF-8 CSV or one-sheet XLSX with a header row, up to 1 MiB and 200 data rows. Map Arabic and English company names and activities and a country from the directory reference records. Format contact and registration identifiers as text in Excel. Applying creates private drafts. A different reviewer can publish a batch if its license permits publication. Applying or rolling back clears the staged cells. Import tests also use local port 3106.

## M7 staging preparation

1. On an isolated staging host use the existing private `backend/.env`. Set `NODE_ENV=development`, `PORT=3000`, `WEB_ORIGIN=http://127.0.0.1:8765`, `MAILPIT_PORT=8025`, and privately supply `POSTGRES_PASSWORD` and `DATABASE_URL` for the dedicated `index_m7_test` database. Use the existing private PostgreSQL cluster only if you can create this separate database without modifying existing records. From `backend/` run:

   ```powershell
   docker compose config --quiet
   docker compose up -d --wait db mail
   docker compose exec -T db psql -U index_logistics -d postgres -v ON_ERROR_STOP=1 -c 'CREATE DATABASE index_m7_test'
   npm.cmd ci
   npm.cmd run db:migrate
   npm.cmd run db:status
   npm.cmd run build
   node --env-file=.env --test --test-concurrency=1 test/commercial-chat.test.cjs test/billing.test.cjs test/m7-notifications.test.cjs test/identity.test.cjs test/search.test.cjs
   npm.cmd start
   ```

   Run `CREATE DATABASE` only for first-time staging setup, and `npm.cmd ci` only for a fresh checkout or a changed lockfile. For existing local containers use `docker compose start --wait db mail` and preserve their volumes. Run `Invoke-RestMethod http://127.0.0.1:3000/api/v1/health/ready` in a second terminal. Use synthetic users, commercial profiles and billing data only.
2. Verify each supplier/exporter and importer organization against its memberships and license evidence before issuing an approved profile. A user account label does not establish an organization role. A staging billing administrator with fresh MFA assigns `supplier`, `importer`, or both with an evidence reference through `PUT /api/v1/billing/admin/organizations/:id/roles`. The administrator cannot review their own organization. The supplier picks a member organization when several are eligible. Commercial messages always use the approved organization pair. The importer organization owner or admin records consent for specific fields and a company revision. An independent directory reviewer with fresh MFA records a separate legal approval reference. Revocation closes existing and pending consent, and a company revision invalidates older approval. No real role mappings or grants are seeded.
3. Obtain the Paymob regional **test** secret/public/HMAC keys, the signed callback `owner` value, and the test integration ID for each approved currency. In the isolated staging environment, set `M7_PAYMOB_SANDBOX=1`, `M7_PAYMOB_REGION`, `M7_PAYMOB_SECRET_KEY`, `M7_PAYMOB_PUBLIC_KEY`, `M7_PAYMOB_HMAC_SECRET`, `M7_PAYMOB_OWNER_ID`, `M7_PAYMOB_TEST_INTEGRATIONS` (a JSON object mapping currency codes to integer test integration IDs), and the HTTPS `M7_PAYMOB_NOTIFICATION_URL` and `M7_PAYMOB_RETURN_URL`. Set `M7_PAYMOB_API_KEY` only if testing authenticated reconciliation. Route only the approved HTTPS staging callback to `POST /api/v1/billing/paymob/processed`, keep PostgreSQL and Mailpit private, and omit callback query strings from access logs. Verify merchant USD support, successful/failed sandbox payments, a replay, a refund and the merchant-specific chargeback workflow. Return URLs only return the user to the app. The browser never grants access.
4. From the Flutter root run `flutter analyze`, `flutter test test/monetization_widget_test.dart test/community_cubit_test.dart test/widget_test.dart test/access_preview_test.dart`, and `flutter build web --release --dart-define=INDEX_API_URL=http://127.0.0.1:3000/api/v1/`. Add `--dart-define=INDEX_SANDBOX_CHECKOUT=true` only for isolated Paymob checkout. For interactive review run `flutter run -d edge --web-hostname=127.0.0.1 --web-port=8765` with the same defines. No mobile payment links route to Paymob.

   For approved isolated native billing tests only, set `M7_NATIVE_SANDBOX=1`. For Play Billing provide `M7_PLAY_PACKAGE_NAME`, `M7_PLAY_PRODUCT_ID`, and `M7_PLAY_ACCESS_TOKEN_FILE` containing a short-lived token with the `androidpublisher` scope and access to the test app. Use Play license testers. For StoreKit provide `M7_APP_STORE_BUNDLE_ID`, `M7_APP_STORE_PRODUCT_ID`, `M7_APP_STORE_KEY_ID`, `M7_APP_STORE_ISSUER_ID`, `M7_APP_STORE_KEY_FILE` containing the App Store Connect signing key, and `M7_APP_STORE_ROOT_CA_FILE` containing the trusted Apple DER root certificate. Use an App Store sandbox tester and a signed iOS build on macOS. Verify purchase, restore, renewal, and revoked purchase reporting before approval. Native test entitlement changes require server verification, and native receipts remain store-issued. Production store activation and unattended store lifecycle reconciliation require a separate approval and verified delivery from App Store Server Notifications and Google Play RTDN.
5. Keep external delivery disabled by default. For isolated synthetic delivery testing, use `M7_TEST_DELIVERY=1` plus `M7_TEST_EMAIL=1` for local Mailpit. Push requires `M7_DEVICE_REGISTRATION=1`, the existing private-storage key (`M6_KEY_FILE` or development-only `M6_KEY`), `M7_TEST_FCM_PROJECT` and `M7_TEST_FCM_ACCESS_TOKEN_FILE` pointing to a short-lived OAuth token with the FCM scope. Build a dedicated test app with `INDEX_TEST_PUSH=true`, `INDEX_FCM_API_KEY`, `INDEX_FCM_APP_ID`, `INDEX_FCM_SENDER_ID`, and `INDEX_FCM_PROJECT` as `--dart-define` values. For iOS also supply `INDEX_FCM_IOS_BUNDLE_ID`, APNs credentials and Push Notifications capability. For Web supply `INDEX_FCM_VAPID_KEY` and serve an official Firebase Messaging service worker configured for the same test project at `/firebase-messaging-sw.js`. Register through Notification preferences after granting platform permission. Rotate a test token, revoke it, and verify `NotificationDelivery` transitions in the staging database. The worker accepts only verified `example.test` recipients. Production sender/relay credentials, FCM IAM authorization and device end-to-end approval remain separate prerequisites.
6. Before any production migration, back up and rehearse restoration, and review the migrations against a private staging database. With `M6_POSTGRES_PASSWORD_FILE`, `M6_DATABASE_URL_FILE`, `M6_MIGRATION_DATABASE_URL_FILE`, and `M6_SECURITY_KEY_FILE` pointing to private files, run `docker compose -f compose.production.yaml config --quiet`. To prepare images on an approved staging host run `docker compose -f compose.production.yaml build migrate api`. Keep database and Mailpit ports private and confirm loopback API bindings. Stage the release web artifact separately. Obtain explicit owner approval before changing the production community gate, configuring live payments or external delivery, or deploying to Contabo.

## Global Trade Explorer staging

Apply `npm run db:migrate` to the isolated synthetic database before starting the API. Explorer routes reject production requests. To expose Explorer in a private Flutter release build, use `--dart-define=INDEX_TRADE_EXPLORER=true` with the approved staging API URL. Keep this flag absent from customer builds.

1. Publish the country and product reference records, assign country regions through `PUT /api/v1/trade-explorer/admin/countries/:code/region`, and confirm the product-to-HS classifications for the period being imported.
2. With fresh MFA and the directory-reviewer role, open **Trade data imports** in Administration and upload UTF-8 CSV or single-sheet XLSX. Enter the publication license reference. Use the canonical headers below or pass a JSON column mapping from canonical names to sheet headers.
3. An independent directory reviewer inspects the draft and confirms the evidence and publication license before publishing. Withdrawal immediately hides the batch without deleting its rows.

| Row type | Required canonical headers | Optional canonical headers |
| --- | --- | --- |
| `national` | `type, reporterCode, direction, originCode, destinationCode, productId, hsCodeId, periodStart, periodEnd, source` | `value, currency` and `quantity, unit` as pairs |
| `company` | `type, originCode, destinationCode, productId, hsCodeId, companyId, companyRole, observedOn, source, sourceReference` | `postId` for a published, consented importer contact post or supplier offer belonging to the same organization |

Use ISO country codes, UUIDs from the approved reference catalog, and `YYYY-MM-DD` dates. The reporting country is the destination for imports and the origin for exports. Company evidence requires an explicit supplier or importer role matching the corresponding route country and an approved commercial profile. A protected importer result links only to the existing M7 community flow when consent permits it. Product and partner statistics come from reviewed national rows. Company results require their own independently reviewed evidence.

The focused backend checks run with `node --env-file=.env --test --test-concurrency=1 test/trade-explorer.test.cjs test/commercial-chat.test.cjs` against a dedicated synthetic database. From the Flutter root run `flutter test test/global_trade_explorer_test.dart test/community_cubit_test.dart test/monetization_widget_test.dart`.

## Leopard and Forage in the local environment

Set `LEOPARD_REVIEWER_IDS` to the comma-separated user UUIDs of owner-approved staff reviewers in the local backend process environment. The inbox also requires an existing staff role and a fresh MFA session. Run `npm run db:migrate` to apply the Leopard status and audit migration. Customers can submit a freight request with consent, see the review status, and update the shipment details when requested. Earlier requests authorized for local storage need explicit consent before they appear in the staff inbox. Status notifications use the in-app inbox only. This workflow keeps Leopard freight and the staff inbox behind the existing production guard.

Manage Forage products and companies through the existing catalog and directory workflows. The product buttons recognize published, reviewed directory names for Alfalfa (including Lucerne), Corn (including Maize), and Soybean Meal. Use the matching product IDs in the Trade Explorer CSV/XLSX import. Publish national statistics and company evidence through independent review. Supplier profiles use the directory. Eligible supplier offers and importer contact posts use the consented Community flow, with M7 identity protections and entitlement checks applied by the server.

## Isolated functional testing on Ubuntu 24.04

The standalone `compose.functional.yaml` uses project `index-logistics-functional`, PostgreSQL database `index_logistics_functional_test`, a dedicated volume, credentials and web root, and loopback web port `18766`. Its API and database join internal networks. Only the web proxy joins the tunnel-facing network. The long-running services have a combined limit of 2.75 CPUs and 1,504 MiB memory. The installer requires 10 GB of free disk for the release and image build. The migration and seed run sequentially. Coordinate the image build with other VPS work.

The production image verifies its embedded profile before starting. The functional image requires its own profile, explicit test mode, the isolated database and role, and disabled M7 provider flags. The API rejects checkout, payment callbacks, native verification, reconciliation, in this environment. Registration and password reset challenges use Mailpit on a dedicated internal network without published HTTP or SMTP ports or a configured relay. Use synthetic addresses and retrieve challenges through an authorized Docker session. Mailpit is ephemeral and capped at 100 messages. Subscriptions use synthetic entitlements, and freight and community actions remain internal. The isolated proxy only publishes an IPv4 loopback port. Continue using the existing SSH account and tunnel restrictions.

The public Flutter app contains customer workflows. Future desktop administration and Leopard management clients should use separate application entry points and releases, backed by the existing APIs, server-side roles, MFA and audit logs.

For an update to a healthy functional deployment, back up its database as below, then run "docker compose --env-file /srv/index-logistics-functional/private/compose.env -p index-logistics-functional -f /srv/index-logistics-functional/src/backend/compose.functional.yaml stop web api" before invoking the replacement installer with "recover". PostgreSQL remains running. The Mailpit inbox can be queried from the running API container using http://mail:8025/api/v1/messages. Staff MFA enrollment is available through the existing authorized backend API.

Build and package on Windows from a clean checkout of the approved commit with Flutter on PATH. The package archives the backend inputs directly from that commit and records its full hash in `source-revision.txt`.

```cmd
for /f %H in ('git rev-parse HEAD') do set "REV=%H"
flutter pub get --offline
flutter build web --release --no-pub --dart-define=INDEX_API_URL=/api/v1/ --dart-define=INDEX_FUNCTIONAL_TEST=true --dart-define=INDEX_TRADE_EXPLORER=true --output=build/functional-verification-web
powershell -NoProfile -ExecutionPolicy Bypass -File backend\deploy\package-functional.ps1 -Revision %REV%
certutil -hashfile build\index-functional-bundle.tar.gz SHA256
```

After explicit deployment approval, transfer the archive and log in to the VPS.

```cmd
scp build\index-functional-bundle.tar.gz indexadmin@77.216.185.183:/tmp/
ssh indexadmin@77.216.185.183
```

On the VPS run `sudo -i`, then paste the following and enter the SHA-256 printed by Windows. The installation runs as a systemd unit and logs to the journal. If SSH disconnects, check the existing unit before retrying. A failed run can be retried with the same archive and hash after the unit exits. The installer rejects replacement bundles for the same installation.

```bash
set -euo pipefail
nproc
free -h
df -h /srv
docker version --format '{{.Server.Version}}'
docker compose version
ss -ltn 'sport = :18766'
docker ps --filter label=com.docker.compose.project=index-logistics-contabo-staging
read -r -p 'Verified release SHA-256: ' sha
[[ "$sha" =~ ^[a-f0-9]{64}$ ]]
install -d -m 0700 /var/lib/index-functional-release
release=/var/lib/index-functional-release
install -m 0600 /tmp/index-functional-bundle.tar.gz "$release/bundle.tar.gz"
printf '%s  %s\n' "$sha" "$release/bundle.tar.gz" | sha256sum -c -
tar -xOzf "$release/bundle.tar.gz" src/backend/deploy/functional-stage.sh > "$release/install.sh"
bash -n "$release/install.sh"
bash "$release/install.sh" preflight
systemd-run --unit="index-functional-install-$(date +%s)" /bin/bash "$release/install.sh" install "$release/bundle.tar.gz" "$sha"
journalctl -u 'index-functional-install-*' -n 100 --no-pager
```

For a partial installation that reached PostgreSQL setup but failed before the API or web service started, use the replacement bundle's installer with `recover`. Supply the known previous bundle SHA-256. Recovery checks the installed checksum, rejects running functional API and web containers, and requires the existing functional volume and secret files. It saves the previous source and web trees under `/srv/index-logistics-functional/recovery-<previous-sha256>`. The installer reuses the database volume and credentials. After an interrupted recovery, retry the same verified bundle and checksum pair.

```bash
old_sha=$(cat /srv/index-logistics-functional/release.sha256)
backup=$(mktemp /var/lib/index-functional-release/db-before-recovery.XXXXXX)
docker exec index-logistics-functional-db-1 pg_dump -Fc -U index_functional_owner -d index_logistics_functional_test > "$backup"
test -s "$backup"
sha256sum "$backup"
unit="index-functional-recover-$(date +%s)"
systemd-run --unit="$unit" /bin/bash "$release/install.sh" recover "$release/bundle.tar.gz" "$sha" "$old_sha"
journalctl -fu "$unit"
```

Use a second local port to preserve the original staging tunnel.

```cmd
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18081:127.0.0.1:18766 indexadmin@77.216.185.183
```

Open `http://127.0.0.1:18081/`. The root-only file `/srv/index-logistics-functional/private/fixture-password` holds the distinct passwords for `supplier`, `subscriber`, `importer`, `submitter` and `reviewer`, each under `@functional.example.test`. Staff MFA enrollment is handled separately through the authorized backend API. Treat the country names as geographic labels and the companies, trade values, HS classifications and entitlement as synthetic test data.

| Acceptance path | Expected outcome |
| --- | --- |
| English and Arabic Home and Discover | Both same-size cards navigate in the chosen direction. The bilingual synthetic environment banner follows the selected language. |
| Country and product filters | Search Egypt, Saudi Arabia, UAE, Germany, United States and China. Verify alfalfa, corn, soybean meal, grapes and furniture. Egypt has more than one results page for each direction. |
| Partners and HS codes | Filter Egypt by US partner, corn HS prefix `1005`, and year. Reverse direction and compare reporting countries and results. |
| Review and company privacy | Submit a separate draft as `submitter`. Self-approval fails. Approve as `reviewer` and test withdrawal. Egypt import / US / corn shows reviewed supplier evidence and a protected importer. Search by a protected company's name must reveal no match. |
| Entitlements and consent | Compare `supplier` with `subscriber`. Use the consented importer post, test visibility through the second qualifying reply and the lock on the third, then revoke the synthetic entitlement or importer consent. |
| Isolation | Confirm direct API payment routes return `503`. Verify readiness through SSH and check that public port `18766` is closed from outside the VPS. |
| Future service coverage | Use the standard catalog, directory, community, admin, freight and calculator routes with synthetic fixtures. Record unseeded workflows separately. |

On the VPS, verify the health endpoint, host bindings, and API egress routes from a root Bash shell.

```bash
set -euo pipefail
root=/srv/index-logistics-functional
cd "$root/src/backend"
dc() { docker compose --env-file "$root/private/compose.env" -p index-logistics-functional -f compose.functional.yaml "$@"; }
dc ps
curl -fsS http://127.0.0.1:18766/api/v1/health/ready
dc exec -T api node < deploy/verify-functional.cjs
test "$(dc port web 8080)" = 127.0.0.1:18766
for svc in api db; do
  test "$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$(dc ps -q "$svc")")" = 0
done
dc exec -T api cat /proc/net/route | awk 'NR>1 && $2=="00000000"{bad=1} END{exit bad}'
if dc exec -T api test -r /proc/net/ipv6_route; then
  dc exec -T api cat /proc/net/ipv6_route | awk '$1=="00000000000000000000000000000000" && $2=="00" && $NF!="lo"{bad=1} END{exit bad}'
fi
ss -ltn 'sport = :18766'
ip -6 -o addr show scope global
```

From Windows CMD, the tunnel request must succeed and the direct public request must fail. If the VPS has a public IPv6 address, repeat the direct request with its address in brackets and `curl.exe -6`.

```cmd
curl.exe --noproxy "*" --fail http://127.0.0.1:18081/api/v1/health/ready
curl.exe --noproxy "*" --connect-timeout 5 -v http://77.216.185.183:18766/api/v1/health/ready
```

Rollback stops only the functional project and retains its volume, release and secrets. Capture the restricted container IDs before rollback and compare them afterwards.

```bash
set -euo pipefail
restricted() { docker ps -q --filter label=com.docker.compose.project=index-logistics-contabo-staging | sort; }
before=$(restricted)
bash /var/lib/index-functional-release/install.sh stop
test -z "$(docker ps -q --filter label=com.docker.compose.project=index-logistics-functional)"
test -z "$(ss -H -ltn 'sport = :18766')"
docker volume inspect index-logistics-functional_functional_database >/dev/null
test "$(restricted)" = "$before"
curl -fsS http://127.0.0.1:18765/api/v1/health/ready
```

## Restricted Contabo staging on Ubuntu 24.04

Run this procedure only after deployment approval. Use Docker Engine 28 or later and Compose 2.24.4 or later. The staging profile exposes the web proxy on VPS loopback for SSH forwarding. PostgreSQL, the NestJS service, and the migration job have no published ports. Mailpit is absent. Keep provider credentials out of staging. The release retains the production gates for Explorer, commercial interactions, payments and external notifications.

From the Windows checkout, build and transfer the committed source and compiled site. Replace `DEPLOY_USER@CONTABO_HOST` with the approved SSH account and host.

```powershell
flutter build web --release --dart-define=INDEX_API_URL=/api/v1/ --output=build/contabo-staging-web
git archive --format=tar --output=build/index-staging-source.tar HEAD
tar -cf build/index-staging-web.tar -C build/contabo-staging-web .
scp build/index-staging-source.tar build/index-staging-web.tar DEPLOY_USER@CONTABO_HOST:/tmp/
ssh DEPLOY_USER@CONTABO_HOST
```

On the VPS, run the following in a root Bash shell (`sudo -i`). Use a new staging directory and a new Compose database volume. The commands stop if the staging directory or volume already exists.

```bash
set -euo pipefail
docker version --format '{{.Server.Version}}'
docker compose version
stage=/srv/index-logistics-staging
test ! -e "$stage"
if docker volume inspect index-logistics-contabo-staging_database >/dev/null 2>&1; then
  exit 1
fi
install -d -m 0755 "$stage/src" "$stage/web"
install -d -m 0700 "$stage/private"
tar -xf /tmp/index-staging-source.tar -C "$stage/src"
tar -xf /tmp/index-staging-web.tar -C "$stage/web"
chmod -R a+rX "$stage/web"
umask 077
cp "$stage/src/backend/.env.staging.example" "$stage/private/compose.env"
db_password=$(openssl rand -hex 32)
app_password=$(openssl rand -hex 32)
printf '%s\n' "$db_password" > "$stage/private/postgres-password"
printf 'postgresql://index_logistics:%s@db:5432/index_logistics\n' "$db_password" > "$stage/private/migration-db-url"
printf 'postgresql://index_staging_app:%s@db:5432/index_logistics\n' "$app_password" > "$stage/private/runtime-db-url"
openssl rand -base64 32 > "$stage/private/security-key"
chmod 0444 "$stage/private/"{postgres-password,migration-db-url,runtime-db-url,security-key}

cd "$stage/src/backend"
dc() { docker compose --env-file "$stage/private/compose.env" -f compose.production.yaml -f compose.staging.yaml "$@"; }
dc config --quiet
dc build migrate api
dc up -d --wait db
{
  printf "CREATE ROLE index_staging_app WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD '%s';\n" "$app_password"
  cat <<'SQL'
GRANT CONNECT ON DATABASE index_logistics TO index_staging_app;
GRANT USAGE ON SCHEMA public TO index_staging_app;
ALTER DEFAULT PRIVILEGES FOR ROLE index_logistics IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO index_staging_app;
ALTER DEFAULT PRIVILEGES FOR ROLE index_logistics IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO index_staging_app;
SQL
} | dc exec -T db psql -v ON_ERROR_STOP=1 -U index_logistics -d index_logistics
unset db_password app_password
dc run --rm --no-deps migrate
dc exec -T db psql -v ON_ERROR_STOP=1 -U index_logistics -d index_logistics \
  -c 'REVOKE ALL ON TABLE "_prisma_migrations" FROM index_staging_app;'
dc up -d --wait --no-deps api
dc up -d --wait --no-deps web
dc ps
curl -fsS http://127.0.0.1:18765/api/v1/health/ready
curl -fsS -o /dev/null http://127.0.0.1:18765/
test "$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:18765/api/v1/trade-explorer/countries)" = 503
test "$(dc port web 8080)" = 127.0.0.1:18765
test "$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$(dc ps -q db)")" = 0
test "$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$(dc ps -q api)")" = 0
ss -lnt
```

From the workstation, open the SSH tunnel and visit `http://127.0.0.1:8765/`.

```powershell
ssh -N -o ExitOnForwardFailure=yes -L 8765:127.0.0.1:18765 DEPLOY_USER@CONTABO_HOST
```

After approval and startup, verify from a separate host that the VPS public address does not accept connections on 18765, 3000, 5432 or 8025. Keep the existing SSH access restrictions. When replacing the API container, restart the web proxy to refresh its upstream address.
