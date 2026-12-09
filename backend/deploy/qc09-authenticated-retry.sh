#!/usr/bin/env bash
set -euo pipefail
umask 077

[[ $(id -u) == 0 ]] || { echo 'Run from a root systemd unit.' >&2; exit 1; }
work=$(realpath -- "${1:?Pass the stopped disposable acceptance run directory}")
tests=$(realpath -- "${2:?Pass the checksummed acceptance script directory}")
[[ "$work" =~ ^/var/lib/index-qc09-stage6/run\.[A-Za-z0-9]{8}$ ]] || exit 1
[[ "$tests" =~ ^/var/lib/index-qc09-stage6/auth-kit\.[A-Za-z0-9]{8}$ ]] || exit 1
(cd "$tests" && sha256sum --strict -c SHA256SUMS)
test "$(stat -c '%a:%u' "$work")" = '700:0'
test "$(stat -c '%a:%u' "$tests")" = '700:0'
suffix=$(basename "$work" | tr '[:upper:]' '[:lower:]' | tr '.' '-')
clone="index-qc09-live-$suffix"
live="$work/functional"
compose="$work/source/backend/compose.functional.yaml"
original=/srv/index-logistics-functional
candidate=53b627129d1446fd97274aef8c7fe51282429aff993c1b874a948bd04fcd10a0
image="index-logistics-functional-api:${candidate:0:12}"

test "$(cat "$original/release.sha256")" = "$candidate"
grep -Fxq "INDEX_FUNCTIONAL_ROOT=$live" "$live/private/compose.env"
grep -Fxq "INDEX_FUNCTIONAL_RELEASE=${candidate:0:12}" "$live/private/compose.env"
for f in fixture-password migration-db-url; do
  test -s "$live/private/$f"
  test "$(stat -c '%a:%u' "$live/private/$f")" = '444:0'
done

dc() {
  docker compose --env-file "$live/private/compose.env" -p "$clone" -f "$compose" -f "$live/override.yaml" "$@"
}
restricted() {
  docker ps -a --filter label=com.docker.compose.project=index-logistics-contabo-staging --format '{{.ID}} {{.Names}}' | sort
}

snapshot=$(mktemp -d "$work/auth-retry.XXXXXXXX")
restricted > "$snapshot/restricted-before"
test -s "$snapshot/restricted-before"
exec > >(tee "$snapshot/results.log") 2>&1
printf 'Authentication retry evidence: %s\n' "$snapshot"

volume="${clone}_functional_database"
test "$(docker volume inspect -f '{{index .Labels "com.docker.compose.project"}}' "$volume")" = "$clone"
test -z "$(docker ps -q --filter "label=com.docker.compose.project=$clone")"
db=$(dc ps -aq db)
api=$(dc ps -aq api)
for id in "$db" "$api"; do
  [[ "$id" =~ ^[0-9a-f]+$ ]] || exit 1
  test "$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$id")" = "$clone"
  test "$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$id")" = 0
done
test "$(docker inspect -f '{{.Config.Image}}' "$api")" = "$image"
test "$(docker inspect -f '{{.Image}}' "$api")" = "$(docker image inspect -f '{{.Id}}' "$image")"
for name in data application mailbox; do
  test "$(docker network inspect -f '{{.Internal}}' "${clone}_$name")" = true
  test "$(docker network inspect -f '{{index .Labels "com.docker.compose.project"}}' "${clone}_$name")" = "$clone"
done
test "$(docker inspect -f '{{range $name, $settings := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$api" |
  sed '/^$/d' | sort)" = "$(printf '%s\n' "${clone}_application" "${clone}_data" "${clone}_mailbox")"

cleanup() { dc stop api db </dev/null; }
trap cleanup EXIT
dc start db </dev/null
for attempt in $(seq 1 45); do
  if docker exec "$db" pg_isready -q -U index_functional_owner -d index_logistics_functional_test </dev/null; then break; fi
  sleep 2
done
docker exec "$db" pg_isready -q -U index_functional_owner -d index_logistics_functional_test </dev/null
dc start api </dev/null
for attempt in $(seq 1 45); do
  if [[ "$(docker inspect -f '{{.State.Health.Status}}' "$api")" == healthy ]]; then break; fi
  sleep 2
done
test "$(docker inspect -f '{{.State.Health.Status}}' "$api")" = healthy

# Override the application's inherited entrypoint. Only the test process runs.
base=(--rm --pull=never --entrypoint node --user node --read-only --cap-drop ALL
  --security-opt no-new-privileges:true --network "container:$api"
  --memory 256m --cpus 1
  --mount "type=bind,src=$live/private/fixture-password,dst=/run/secrets/fixture_password,readonly")
owner=(--mount "type=bind,src=$live/private/migration-db-url,dst=/run/secrets/disposable_owner,readonly")

docker run "${base[@]}" "${owner[@]}" "$image" -e '
const assert = require("node:assert/strict");
const fs = require("node:fs");
(async () => {
  assert.equal(process.env.NODE_ENV, "test");
  assert.equal(process.env.INDEX_CONTAINER, "1");
  assert.equal(process.env.INDEX_FUNCTIONAL_TEST, "1");
  assert.equal(fs.readFileSync("/app/.index-runtime", "utf8").trim(), "functional");
  assert.ok(!Object.entries(process.env).some(([k,v]) => /^(M7_|ZOHO_|LEOPARD_ZOHO_)/.test(k) && v && v !== "0"));
  assert.ok(!fs.existsSync("/run/secrets/database_url"));
  for (const file of ["fixture_password", "disposable_owner"]) {
    const path = "/run/secrets/" + file;
    fs.accessSync(path, fs.constants.R_OK);
    assert.ok(fs.readFileSync("/proc/self/mountinfo", "utf8").split("\n")
      .some(row => { const fields = row.split(" "); return fields[4] === path && fields[5].split(",").includes("ro"); }));
  }
  const url = new URL(fs.readFileSync("/run/secrets/disposable_owner", "utf8").trim());
  assert.ok(url.hostname === "db" && url.username === "index_functional_owner" &&
    url.pathname === "/index_logistics_functional_test" && url.password && !url.search && !url.hash);
  const ready = await fetch("http://127.0.0.1:3000/api/v1/health/ready", {signal: AbortSignal.timeout(5000)});
  assert.equal(ready.status, 200);
  console.log("PASS test-only Node entrypoint, immutable profile, read-only secret mounts and disposable API loopback.");
})().catch(error => { console.error("Runner preflight failed:", error.code || error.name); process.exitCode = 1; });
' </dev/null

directory=0
workflows=0
docker run "${base[@]}"   -e QC09_API_BASE=http://127.0.0.1:3000/api/v1/   -e QC09_FIXTURE_PASSWORD_FILE=/run/secrets/fixture_password   --mount "type=bind,src=$tests/qc09-directory-acceptance.cjs,dst=/app/qc09-directory.cjs,readonly"   "$image" /app/qc09-directory.cjs --skip-workload </dev/null || directory=$?

docker run "${base[@]}" "${owner[@]}"   --mount "type=bind,src=$tests/qc09-authenticated-workflows.cjs,dst=/app/qc09-workflows.cjs,readonly"   "$image" /app/qc09-workflows.cjs </dev/null || workflows=$?

printf 'Directory/M7 exit: %s\nAuthenticated workflows exit: %s\n' "$directory" "$workflows"
cleanup
trap - EXIT
test -z "$(docker ps -q --filter "label=com.docker.compose.project=$clone")"
restricted > "$snapshot/restricted-after"
diff -u "$snapshot/restricted-before" "$snapshot/restricted-after"
for port in 18765 18766; do
  printf 'Readiness on %s: ' "$port"
  curl -fsS "http://127.0.0.1:$port/api/v1/health/ready"
  printf '\n'
done
[[ "$directory" == 0 && "$workflows" == 0 ]]
