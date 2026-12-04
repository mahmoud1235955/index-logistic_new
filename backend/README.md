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
