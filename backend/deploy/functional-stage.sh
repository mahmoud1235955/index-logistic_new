#!/usr/bin/env bash
set -euo pipefail
umask 077

root=/srv/index-logistics-functional
project=index-logistics-functional
port=18766
url="http://127.0.0.1:$port"
[[ $(id -u) == 0 ]] || { echo 'Run this script from a root systemd unit.' >&2; exit 1; }
install -d -m 0755 "$root"
exec 9>"$root/deploy.lock"
flock -n 9

if [[ ${1:-} == stop ]]; then
  cd "$root/src/backend"
  docker compose --env-file "$root/private/compose.env" -p "$project" -f compose.functional.yaml stop
  exit
fi

[[ $# == 3 && $1 == install && $3 =~ ^[a-f0-9]{64}$ ]] || { echo 'Usage: install BUNDLE SHA256 | stop' >&2; exit 2; }
archive=$(realpath -- "$2")
sha=$3
printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -
[[ $(docker version --format '{{.Server.Version}}' | cut -d. -f1) -ge 28 ]]
docker compose version
[[ $(df -Pm "$root" | awk 'NR==2 {print $4}') -ge 10240 ]]
[[ $(nproc) -ge 4 ]]
[[ $(awk '/^MemTotal:/ {print $2}' /proc/meminfo) -ge 7340032 ]]
restricted_ids() {
  docker ps -aq --filter label=com.docker.compose.project=index-logistics-contabo-staging | sort
}
restricted_before=$(restricted_ids)

# Keep one release per root. On interruption rerun the same verified bundle.
if [[ -f "$root/release.sha256" ]]; then
  [[ $(cat "$root/release.sha256") == "$sha" ]] || { echo 'Different release already installed.' >&2; exit 1; }
else
  [[ ! -e "$root/src" && ! -e "$root/web" ]]
  if docker volume inspect "${project}_functional_database" >/dev/null 2>&1; then
    echo 'Existing functional volume needs operator review.' >&2
    exit 1
  fi
  [[ -z $(ss -H -ltn "sport = :$port") ]] || { echo 'Functional loopback port is already in use.' >&2; exit 1; }
  printf '%s\n' "$sha" > "$root/release.sha256"
fi

if [[ ! -e "$root/src" || ! -e "$root/web" ]]; then
  unpack=$(mktemp -d "$root/unpack.XXXXXX")
  tar -xzf "$archive" --no-same-owner --no-same-permissions -C "$unpack"
  test -s "$unpack/src/backend/compose.functional.yaml"
  test -s "$unpack/web/index.html"
  test -s "$unpack/web/main.dart.js"
  chmod -R a+rX "$unpack/web"
  for part in src web; do
    if [[ ! -e "$root/$part" ]]; then mv -T -- "$unpack/$part" "$root/$part"; fi
  done
fi

install -d -m 0700 "$root/private"
private="$root/private"
write_once() {
  if [[ ! -s "$private/$1" ]]; then
    local file
    file=$(mktemp "$private/file.XXXXXX")
    cat > "$file"
    chmod 0444 "$file"
    mv -T -- "$file" "$private/$1"
  else
    cat >/dev/null
  fi
}
openssl rand -hex 32 | write_once postgres-password
openssl rand -hex 32 | write_once runtime-password
printf 'postgresql://index_functional_owner:%s@db:5432/index_logistics_functional_test\n' "$(cat "$private/postgres-password")" | write_once migration-db-url
printf 'postgresql://index_functional_app:%s@db:5432/index_logistics_functional_test\n' "$(cat "$private/runtime-password")" | write_once runtime-db-url
openssl rand -base64 32 | write_once security-key
printf '{"submitter":"%s","reviewer":"%s","supplier":"%s","importer":"%s","subscriber":"%s"}\n' \
  "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" \
  "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" | write_once fixture-password
printf 'INDEX_FUNCTIONAL_ROOT=%s\nINDEX_FUNCTIONAL_RELEASE=%s\n' "$root" "${sha:0:12}" | write_once compose.env

cd "$root/src/backend"
dc() { docker compose --env-file "$private/compose.env" -p "$project" -f compose.functional.yaml "$@"; }
dc config --quiet
dc build migrate api
dc up -d --wait db
{
  printf "SELECT 'CREATE ROLE index_functional_app WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD ''%s''' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'index_functional_app') \\gexec\n" "$(cat "$private/runtime-password")"
  cat <<'SQL'
GRANT CONNECT ON DATABASE index_logistics_functional_test TO index_functional_app;
GRANT USAGE ON SCHEMA public TO index_functional_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO index_functional_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO index_functional_app;
SQL
} | dc exec -T db psql -q -v ON_ERROR_STOP=1 -U index_functional_owner -d index_logistics_functional_test
dc run --rm --no-deps migrate
dc exec -T db psql -q -v ON_ERROR_STOP=1 -U index_functional_owner -d index_logistics_functional_test \
  -c 'REVOKE ALL ON TABLE "_prisma_migrations" FROM index_functional_app;'
dc run --rm --no-deps seed
dc up -d --wait --no-deps --force-recreate api
dc exec -T api node < deploy/verify-functional.cjs
dc up -d --no-deps --force-recreate web
curl -fsS --retry 8 --retry-connrefused "$url/api/v1/health/ready"
curl -fsS "$url/main.dart.js" | cmp - "$root/web/main.dart.js"
curl -fsS "$url/api/v1/trade-explorer/countries" | grep -q '"code":"EG"'
[[ $(dc port web 8080) == "127.0.0.1:$port" ]]
for service in db api; do
  [[ $(docker inspect -f '{{len .HostConfig.PortBindings}}' "$(dc ps -q "$service")") == 0 ]]
done
[[ $(restricted_ids) == "$restricted_before" ]]
echo 'Functional frontend and API ready on VPS loopback.'
