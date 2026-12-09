# QC-09 isolated Contabo deployment and acceptance

Status is prepared for review. Execute only after an explicit staging deployment instruction. Host is Ubuntu 24.04 with Docker. Functional staging is separate from `index-logistics-contabo-staging`. Use synthetic fixtures only. Leave payment providers, external delivery, and production gates disabled.

The attachment and quote review policies are approved. Run their [pending acceptance cases](QC09_DEFERRED_ACCEPTANCE.md#community-attachments-and-verified-reviews) in the disposable test project. Verified Service Experience remains unavailable until the application has independently reviewed completed-service evidence.

## Release and upload

Create the release from a clean checkout at the exact reviewed commit. Verify `git status --short` and `git rev-parse HEAD`. From Windows CMD in the checkout:

```cmd
set "REV=REPLACE_WITH_FULL_REVIEWED_COMMIT"
set "QC09_SSH=REPLACE_WITH_APPROVED_SSH_USER_AND_HOST"
flutter build web --release --no-web-resources-cdn --dart-define=INDEX_API_URL=/api/v1/ --dart-define=INDEX_FUNCTIONAL_TEST=true --dart-define=INDEX_TRADE_EXPLORER=true --output=build/qc09-web
powershell -NoProfile -File backend\deploy\package-functional.ps1 -Revision "%REV%" -WebRoot build/qc09-web -Archive build/index-qc09.tar.gz
ssh "%QC09_SSH%" "umask 077; mkdir -p ~/index-qc09-upload"
scp build\index-qc09.tar.gz build\index-qc09.tar.gz.sha256 "%QC09_SSH%:~/index-qc09-upload/"
```

Match the source revision inside the archive to the clean checkout used to build Flutter. Do not upload an archive containing private files or a frontend compiled from a different revision.

## Ubuntu preflight and installation

Run this from the VPS SSH session. Keep the verified archive and the previous verified archive until acceptance and rollback clearance.

```bash
cd "$HOME/index-qc09-upload"
sha256sum -c index-qc09.tar.gz.sha256
tar -xOf index-qc09.tar.gz source-revision.txt
tar -xOf index-qc09.tar.gz src/backend/deploy/functional-stage.sh > install.sh
bash -n install.sh
docker version --format '{{.Server.Version}}'
docker compose version
nproc
free -h
df -h /srv
sudo ss -ltn 'sport = :18766'
docker ps -a --filter label=com.docker.compose.project=index-logistics-contabo-staging --format '{{.ID}} {{.Names}}' | sort > restricted-before.txt
```

Confirm at least four CPUs, 7 GiB RAM and 10 GiB free in the installer target. Confirm a free port for a fresh install, or confirm the listener belongs to the existing functional stack before following the update procedure. For a fresh install run `bash install.sh preflight`. If existing functional data are present, back them up first.

```bash
root=/srv/index-logistics-functional
project=index-logistics-functional
backup="/var/backups/index-functional/$(date -u +%Y%m%dT%H%M%SZ)"
sudo install -d -m 0700 "$backup"
sudo sh -c 'umask 077; docker compose --env-file "$1/private/compose.env" -p "$2" -f "$1/src/backend/compose.functional.yaml" exec -T db pg_dump -U index_functional_owner -Fc index_logistics_functional_test > "$3/database.dump"' _ "$root" "$project" "$backup"
sudo sh -c 'umask 077; tar -czf "$2/release-private.tgz" -C "$1" src web private release.sha256' _ "$root" "$backup"
sudo sh -c 'cd "$1"; sha256sum database.dump release-private.tgz > SHA256SUMS; sha256sum -c SHA256SUMS' _ "$backup"
```

Verify restore from the dump in a **new disposable database** before applying an update. Keep the private archive root-only and follow the owner's encrypted backup storage policy. Never attach the dump or archive to shared logs.

```bash
cd "$HOME/index-qc09-upload"
sha=$(cut -d ' ' -f1 index-qc09.tar.gz.sha256)
sudo install -d -m 0700 /var/lib/index-qc09-release
sudo install -m 0700 install.sh /var/lib/index-qc09-release/install.sh
sudo install -m 0600 index-qc09.tar.gz /var/lib/index-qc09-release/candidate.tar.gz
unit="index-qc09-install-$(date +%s)"
# Fresh install only
sudo systemd-run --unit="$unit" /bin/bash /var/lib/index-qc09-release/install.sh install /var/lib/index-qc09-release/candidate.tar.gz "$sha"
sudo journalctl -u "$unit" -f
```

For an existing functional release, record its previous checksum, verify its backup, and stop **only** the functional project with its current installer. Substitute `recover` and supply the previous checksum as the final argument to the systemd command.

```bash
previous=$(sudo cat /srv/index-logistics-functional/release.sha256)
sudo bash /srv/index-logistics-functional/src/backend/deploy/functional-stage.sh stop
sudo bash /var/lib/index-qc09-release/install.sh preflight
unit="index-qc09-recover-$(date +%s)"
sudo systemd-run --unit="$unit" /bin/bash /var/lib/index-qc09-release/install.sh recover /var/lib/index-qc09-release/candidate.tar.gz "$sha" "$previous"
sudo journalctl -u "$unit" -f
```

The installer provisions roles, applies Prisma migrations, runs the guarded idempotent seed, and starts the loopback web service. Resume an interrupted installation with the same archive and checksum. Verify systemd exit status and logs even if SSH disconnects.

## Isolation and SSH access

```bash
root=/srv/index-logistics-functional
dc() { sudo docker compose --env-file "$root/private/compose.env" -p index-logistics-functional -f "$root/src/backend/compose.functional.yaml" "$@"; }
dc config --quiet
dc ps
curl -fsS http://127.0.0.1:18766/api/v1/health/live
curl -fsS -D - http://127.0.0.1:18766/api/v1/health/ready
sudo ss -ltn
for s in db api mail web; do
  sudo docker inspect "$(dc ps -q "$s")" --format '{{.Name}} {{json .HostConfig.PortBindings}}'
done
sudo docker network inspect index-logistics-functional_data index-logistics-functional_application index-logistics-functional_mailbox --format '{{.Name}} {{.Internal}}'
docker ps -a --filter label=com.docker.compose.project=index-logistics-contabo-staging --format '{{.ID}} {{.Names}}' | sort > "$HOME/index-qc09-upload/restricted-after.txt"
diff -u "$HOME/index-qc09-upload/restricted-before.txt" "$HOME/index-qc09-upload/restricted-after.txt"
```

Only `127.0.0.1:18766` may be mapped for functional web. Confirm private services have no host mappings or shared networks with restricted staging. From a separate trusted test workstation, confirm the VPS public IPv4 and any configured IPv6 do not serve these ports. From the API network, record blocked IPv4 and IPv6 egress using an owner-approved connectivity endpoint with a bounded timeout. Record IPv6 unavailable if the VPS has no IPv6 route. Use no external provider credentials.

```cmd
ssh -NT -o ExitOnForwardFailure=yes -L 18081:127.0.0.1:18766 "%QC09_SSH%"
```

Browse `http://127.0.0.1:18081`. Verify the synthetic functional banner.

## Verification

Use a second clean checkout pinned to the deployed commit for `backend/test`, templates and scripts. The deployment archive contains release inputs and smoke checks. Run the database-backed suite in a disposable PostgreSQL and Mailpit environment with loopback connectivity from the test runner, using database `index_m7_test_qc09`. Its PostgreSQL user needs disposable test database creation rights. Never give that role to the running functional API. Compile, migrate, seed the reference taxonomy and execute:

From the pinned repository root, the following one-off runner shares only the disposable database's loopback network namespace. Choose fresh names per rehearsal and retain the volume for audit.

```bash
source_root=$PWD
suffix=$(date +%s)
reg="index-qc09-regression-$suffix"
secrets=$(mktemp -d)
umask 077
openssl rand -hex 32 > "$secrets/postgres-password"
printf 'postgresql://index_qc09_owner:%s@127.0.0.1:5432/index_m7_test_qc09\n' "$(cat "$secrets/postgres-password")" > "$secrets/database-url"
chmod 0444 "$secrets/postgres-password" "$secrets/database-url"
docker build --target build -t "$reg" "$source_root/backend"
docker volume create "$reg"
docker run -d --name "$reg-db" --network none \
  -e POSTGRES_DB=index_m7_test_qc09 -e POSTGRES_USER=index_qc09_owner \
  -e POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password \
  -v "$secrets/postgres-password:/run/secrets/postgres_password:ro" \
  -v "$reg:/var/lib/postgresql/data" postgres:17-alpine
docker run -d --name "$reg-mail" --network "container:$reg-db" axllent/mailpit:v1.27
for attempt in $(seq 1 30); do
  docker exec "$reg-db" pg_isready -h 127.0.0.1 -U index_qc09_owner -d index_m7_test_qc09 && break
  sleep 2
done
docker exec "$reg-db" pg_isready -h 127.0.0.1 -U index_qc09_owner -d index_m7_test_qc09 || exit 1
docker run --rm --network "container:$reg-db" --user node \
  -e NODE_ENV=test -e MAILPIT_PORT=8025 \
  -v "$secrets/database-url:/run/secrets/database_url:ro" \
  -v "$source_root/backend/test:/app/test:ro" \
  -v "$source_root/backend/scripts:/app/scripts:ro" \
  -v "$source_root/backend/templates:/app/templates:ro" \
  "$reg" sh -ec 'export DATABASE_URL="$(cat /run/secrets/database_url)"; node node_modules/prisma/build/index.js migrate deploy; node scripts/seed-reference.cjs; node --test --test-concurrency=1 test/*.test.cjs'
docker stop "$reg-mail" "$reg-db"
```

For an equivalent separately provisioned test environment, the commands inside the runner are:

```bash
# In the disposable regression runner, from the pinned backend checkout.
# DATABASE_URL is supplied privately. NODE_ENV=test and MAILPIT_PORT=8025.
node node_modules/prisma/build/index.js migrate deploy
node scripts/seed-reference.cjs
node --test --test-concurrency=1 test/*.test.cjs
```

Run the live script from the pinned acceptance checkout on the VPS. The runner shares the functional web container's network namespace, uses its loopback listener, and receives the synthetic fixture secret as a read-only mount. Execute against fresh fixtures because it creates and blocks a synthetic conversation.

```bash
sudo docker run --rm --user node --read-only --cap-drop ALL \
  --security-opt no-new-privileges:true --network "container:$(dc ps -q web)" \
  -e QC09_API_BASE=http://127.0.0.1:8080/api/v1/ \
  -e QC09_FIXTURE_PASSWORD_FILE=/run/secrets/fixture_password \
  -v "$PWD/backend/test/qc09-directory-acceptance.cjs:/tmp/qc09.cjs:ro" \
  -v "$root/private/fixture-password:/run/secrets/fixture_password:ro" \
  node:24-alpine node /tmp/qc09.cjs
```

Capture 200 outcomes, readiness counts, p50/p95/max latency and request IDs for unexpected statuses. Correlate the prior incidents and any recurrence with API logs, PostgreSQL readiness, elapsed time, Prisma/driver codes, container health events and pool pressure. Use a disposable rehearsal for a controlled database outage. Expect liveness 200 and readiness 503 while the database is unavailable, then verify readiness recovery. A 500 or unexpected loss of readiness stays open until diagnosed. A successful retry does not close the incident.

If the 200-request workload has already passed on the deployed revision, pass `--skip-workload` after the live acceptance script filename to rerun only the authenticated workflow and directory assertions. Use fresh synthetic fixtures for each run because those checks block a synthetic conversation.

When using the deployed functional API image as a test client, explicitly override its application entrypoint with `--entrypoint node`, and put the test script path after the image name. This runs the test script without starting another API or mounting an application runtime database URL. The authenticated retry harness reuses a stopped disposable project only when the previous clients did not start and left its seed data untouched. Its read-only owner URL mount is confined to the disposable network and used only by the Leopard workflow fixture and audit checks.

When the disposable functional project uses the private Compose host `db`, run migrations with the Dockerfile's `migration` target and its existing entrypoint. Mount only the disposable project owner's database URL at `/run/secrets/database_url` and attach the job only to the disposable data network. The generic `build` target uses local validation and only accepts loopback URLs. A regression runner that shares its own disposable PostgreSQL network namespace still uses the `build` target and a loopback URL.

For each catalog ID CAT-01 through CAT-35, record the exact route, fixture, intended workflow, expected outcome, actual outcome and status. Use the [V4 taxonomy and status matrix](V4_TRACEABILITY_MATRIX.md) to identify each service. Exercise the related existing module or its explicit gated state. An open directory card verifies navigation only. Record missing data, license and provider capabilities as BLOCKED, and unexecuted cases as NOT TESTED. Cover both country directions, all eight sector routes, combined HS and company filters, paging, contact and quote flows, all roles and tenant boundaries, account saves and follows, Community discussion, reporting and moderation, payment denial, generic notification privacy, and delivery controls. See [the detailed deferred test checklist](QC09_DEFERRED_ACCEPTANCE.md).

| ID | Acceptance task |
|---|---|
| CAT-01 | Find eligible importer discovery and verify protected profiles, evidence, and consent. |
| CAT-02 | Filter exporters and open a published company and linked HS product. |
| CAT-03 | Enter synthetic vehicle and destination data and check the calculator source and missing-rule states. |
| CAT-04 | Filter insurance scope by cargo and country and check availability feedback. |
| CAT-05 | Filter inspection services and verify accreditation evidence is required for claims. |
| CAT-06 | Select an exporter-support market and confirm source coverage. |
| CAT-07 | Browse warehouses by service area and check the licensing information state. |
| CAT-08 | Filter domestic transport by route and equipment. |
| CAT-09 | Open vessel and sea freight services and navigate to DG readiness. |
| CAT-10 | Select air route and cargo scope and open air freight or DG readiness. |
| CAT-11 | Set an international road route and verify cross-border coverage feedback. |
| CAT-12 | Find a forwarding provider and open the authorized freight request journey. |
| CAT-13 | Set express or postal origin and destination and verify provider data availability. |
| CAT-14 | Find commercial representation and inspect country and service coverage. |
| CAT-15 | Filter events by country, sector and date and exercise the empty state. |
| CAT-16 | Enter container and package dimensions and verify orientation, capacity and door checks. |
| CAT-17 | Select a customs clearance jurisdiction and check licensing and quote availability. |
| CAT-18 | Filter packaging by cargo and open related DG tools. |
| CAT-19 | Select customs procedure scope and verify official source or unavailable state. |
| CAT-20 | Submit adviser scope and verify integration gating. |
| CAT-21 | Plan personal baggage or relocation and check source coverage. |
| CAT-22 | Inspect special import readiness and permit requirements. |
| CAT-23 | Select personal e-commerce import destination and inspect threshold coverage. |
| CAT-24 | Browse a published job and verify account, audience and expiry controls. |
| CAT-25 | Compare named time zones and verify clock-change behavior. |
| CAT-26 | Enter a currency pair and rate date and check source or manual-input states. |
| CAT-27 | Create a synthetic freight draft, submit with consent to a permitted recipient, and verify scoped quote reads. |
| CAT-28 | Select an Incoterm and view payment guidance and disabled settlement. |
| CAT-29 | Enter a synthetic tracking reference and verify honest carrier data availability. |
| CAT-30 | Calculate a synthetic emissions case and verify the distinction between estimate and regulatory evidence. |
| CAT-31 | Exercise landed-cost calculation, source and missing or expired rule states. |
| CAT-32 | Filter opportunities or purchase requests and confirm protected identity and targeted communication. |
| CAT-33 | Exercise DG and special shipment readiness without an approval claim. |
| CAT-34 | Enter a chilled or frozen scenario and verify readiness and missing telemetry states. |
| CAT-35 | Open academy and library content and check authorized consulting or enrollment availability. |

All rows above are pending live acceptance.

## Rollback

Keep the functional database volume and credentials. Stop only the functional project. Verify the previous source revision, archived SHA-256 and backup hashes. If the old release is schema-compatible, use its verified installer and bundle with `recover PREVIOUS_BUNDLE PREVIOUS_SHA CURRENT_SHA` in a fresh systemd unit. Repeat readiness, network and restricted-project checks. If migration compatibility is uncertain, first restore into a new isolated volume and verify recovery there. Keep the failed database and backup for investigation. No teardown command should delete volumes or alter restricted staging.

For a restore rehearsal in the disposable regression database container, create a new, empty database with a unique name. Restore the saved database without old ACLs and ownership, then verify record counts and migration history. Never use the functional or restricted database as the restore destination.

```bash
restore="qc09_restore_$(date +%s)"
docker start "$reg-db"
for attempt in $(seq 1 30); do
  docker exec "$reg-db" pg_isready -h 127.0.0.1 -U index_qc09_owner -d postgres && break
  sleep 2
done
docker exec "$reg-db" pg_isready -h 127.0.0.1 -U index_qc09_owner -d postgres || exit 1
docker exec "$reg-db" createdb -U index_qc09_owner "$restore"
sudo cat "$backup/database.dump" | docker exec -i "$reg-db" pg_restore -U index_qc09_owner \
  --no-owner --no-acl --exit-on-error -d "$restore"
docker exec "$reg-db" psql -U index_qc09_owner -d "$restore" -Atc \
  'SELECT count(*) FROM "_prisma_migrations" WHERE finished_at IS NOT NULL AND rolled_back_at IS NULL'
docker stop "$reg-db"
```

## Isolated scanner for the Community acceptance cases

The normal functional bundle starts with uploads failing closed until a scanner is configured. For the scanner-enabled rehearsal use a pinned, verified local ClamAV image with current signature files prepared separately. The scanner uses an internal network with no published ports or external delivery. It must answer ClamAV INSTREAM on port 3310 and accept a stream of at least 10 MiB. Supply an offline scanner configuration and signature material with permissions readable by the scanner UID. Check memory and CPU headroom on the VPS before adding the scanner. Use a disposable functional project for its acceptance tests.

Set the API's 'M6_CLAMAV_HOST' to 'clamav' and 'M6_CLAMAV_PORT' to '3310' only in the disposable Compose override. Join the API and scanner to a dedicated 'internal: true' network. Do not join the scanner to 'tunnel', 'data', 'mailbox' or the restricted staging networks. Mount verified definitions read-only, disable update traffic, set CPU and memory limits, and verify clean and rejected verdicts before uploading test files. Remove the override after the scanner rehearsal. Keep 'M6_KEY_FILE' on the existing functional secret mount and never rotate it during recovery. Database backups and WAL may retain older ciphertext until their configured expiry. Recover a snapshot in isolation, apply holds and deletion/expiry rules, and verify the download path before allowing testers to connect.

## L01 Leopard and mock Zoho acceptance

All live cases remain pending until the isolated deployment and synthetic acceptance run. The [owner decision and provisional mapping](L01_ZOHO_INTEGRATION_DECISION.md) defines the allowed fields and source-of-truth boundaries.

- Submit a synthetic Leopard RFQ with and without confirmed review consent. Confirm stable RFQ identity, close/edit rules, history, and request visibility. Verify staff actor independence and MFA. Use the seeded synthetic reviewer identity, enroll its staff factor via the authorized API, and pass its ID through a functional-only Compose override as 'LEOPARD_REVIEWER_IDS'. Keep the factor secret in the private runner. Never change the restricted stack.
- From Feed Hub choose each product, open both country directions, and open supplier and buyer sections. Check registered and guest behavior, protected importer redaction and authorized company details, and confirm the optional RFQ handoff copies the product name only.
- Exercise the authorized 'organizations/:org/freight/:id/leopard' customer API. Publish mock shipment and quotation events through 'leopard/admin/customer/:id/publish' with a customer-visible payload and unique event UUID. Replay identical events and conflicting duplicates. Check foreign organization, different organization member, nonconsenting actor, missing MFA and production denial. Confirm no private internal field or commercial activity enters customer responses.
- Open a synthetic ticket from the customer UI, retry with the same event UUID, publish a support response against that ticket, and verify bounded, deduplicated storage and generic in-app notification behavior. Call 'leopard/admin/customer/mock/drain' twice and verify pending, attempt and completion counts. Keep all provider egress disabled and confirm zero calls and no customer fields in the mock worker.
- Configure only the isolated scanner. Use a synthetic approved PDF, an invalid PDF and a safe scanner-denial test fixture against 'leopard/admin/customer/:id/documents/:kind'. Check access audit, encrypted content, fresh MFA for staff publication, owner-only download, no-cache response, withdrawal and direct denial for a withdrawn document.
- On a disposable database, run both the prior and new backend test suites after migration, including authorization, concurrency and replay checks. Repeat the earlier 200-request workload with the same workload record shape. Correlate any 500 or post-readiness 503 with request ID, route timing, stack restart events, PostgreSQL and pool diagnostics. Outstanding incidents remain unresolved absent a reproduced cause or new evidence.
