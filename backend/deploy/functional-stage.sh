#!/usr/bin/env bash
set -euo pipefail
umask 077

root=/srv/index-logistics-functional
project=index-logistics-functional
port=18766
url="http://127.0.0.1:$port"

fail() { printf '%s\n' "$*" >&2; exit 1; }

check_host() {
  local version major disk cpus memory
  version=$(docker version --format '{{.Server.Version}}') || fail 'Cannot read the Docker Engine server version.'
  [[ $version =~ ^([1-9][0-9]{0,3})\. ]] || fail "Unrecognized Docker Engine server version: $version"
  major=${BASH_REMATCH[1]}
  (( major >= 28 )) || fail "Docker Engine 28 or later is required (found $version)."
  docker compose version || fail 'Docker Compose is required.'
  disk=$(df -Pm "$1" | awk 'NR==2 {print $4}') || fail 'Cannot measure free disk space.'
  cpus=$(nproc) || fail 'Cannot determine the available CPU count.'
  memory=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo) || fail 'Cannot read host memory.'
  [[ $disk =~ ^[0-9]+$ && $disk -ge 10240 ]] || fail 'At least 10240 MiB of free disk space is required.'
  [[ $cpus =~ ^[0-9]+$ && $cpus -ge 4 ]] || fail 'At least four CPUs are required.'
  [[ $memory =~ ^[0-9]+$ && $memory -ge 7340032 ]] || fail 'At least 7 GiB of host RAM is required.'
  printf 'Preflight passed: Docker %s, %s CPUs, %s KiB RAM, %s MiB free.\n' "$version" "$cpus" "$memory" "$disk"
}

check_port() {
  local listeners
  listeners=$(ss -H -ltn "sport = :$port") || fail 'Cannot check listening sockets.'
  [[ -z $listeners ]] || fail "Functional loopback port $port is already in use."
}

if [[ ${1:-} == preflight && $# == 1 ]]; then
  check_host /srv
  check_port
  exit
fi

[[ $(id -u) == 0 ]] || { echo 'Run this script from a root systemd unit.' >&2; exit 1; }
install -d -m 0755 "$root"
exec 9>"$root/deploy.lock"
flock -n 9

if [[ ${1:-} == stop ]]; then
  cd "$root/src/backend"
  docker compose --env-file "$root/private/compose.env" -p "$project" -f compose.functional.yaml stop
  exit
fi

if ! [[ ${3:-} =~ ^[a-f0-9]{64}$ ]] ||
    ! { [[ $# == 3 && $1 == install ]] || [[ $# == 4 && $1 == recover && $4 =~ ^[a-f0-9]{64}$ && $4 != "$3" ]]; }; then
  fail 'Usage: preflight | install BUNDLE SHA256 | recover BUNDLE SHA256 PREVIOUS_SHA256 | stop'
fi
archive=$(realpath -- "$2")
sha=$3
printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -
check_host "$root"
restricted_ids() {
  docker ps -aq --filter label=com.docker.compose.project=index-logistics-contabo-staging | sort
}
restricted_before=$(restricted_ids)
private="$root/private"

extract_release() {
  unpack=$(mktemp -d "$root/unpack.XXXXXX")
  tar -xzf "$archive" --no-same-owner --no-same-permissions -C "$unpack"
  test -s "$unpack/src/backend/compose.functional.yaml"
  test -s "$unpack/web/index.html"
  test -s "$unpack/web/main.dart.js"
  # These two trees contain code and public assets only. The secret directory keeps mode 0700.
  chmod -R a+rX "$unpack/src" "$unpack/web"
}

if [[ $1 == recover ]]; then
  [[ -f "$root/release.sha256" ]] || fail 'No existing functional release to recover.'
  current=$(cat "$root/release.sha256")
  [[ $current == "$4" || $current == "$sha" ]] || fail 'The existing release does not match the supplied previous checksum.'
  if [[ $current == "$4" ]]; then
    check_port
    for service in api web; do
      running=$(docker ps -q --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$service")
      [[ -z $running ]] || fail "Stop the functional $service before recovery."
    done
    docker volume inspect "${project}_functional_database" >/dev/null || fail 'Expected functional database volume is missing.'
    for secret in postgres-password runtime-password migration-db-url runtime-db-url security-key fixture-password compose.env; do
      [[ -s "$private/$secret" ]] || fail "Existing functional $secret is missing."
    done
    extract_release
    backup="$root/recovery-$4"
    install -d -m 0700 "$backup"
    for part in src web; do
      if [[ ! -e "$backup/$part" ]]; then mv -T -- "$root/$part" "$backup/$part"; fi
      if [[ ! -e "$root/$part" ]]; then mv -T -- "$unpack/$part" "$root/$part"; fi
    done
    compose_env=$(mktemp "$private/compose.XXXXXX")
    printf 'INDEX_FUNCTIONAL_ROOT=%s\nINDEX_FUNCTIONAL_RELEASE=%s\n' "$root" "${sha:0:12}" > "$compose_env"
    mv -T -- "$compose_env" "$private/compose.env"
    marker=$(mktemp "$root/release.XXXXXX")
    printf '%s\n' "$sha" > "$marker"
    mv -T -- "$marker" "$root/release.sha256"
  fi
fi

# Keep one release per root. On interruption rerun the same verified bundle.
if [[ -f "$root/release.sha256" ]]; then
  [[ $(cat "$root/release.sha256") == "$sha" ]] || { echo 'Different release already installed.' >&2; exit 1; }
else
  [[ ! -e "$root/src" && ! -e "$root/web" ]]
  if docker volume inspect "${project}_functional_database" >/dev/null 2>&1; then
    echo 'Existing functional volume needs operator review.' >&2
    exit 1
  fi
  check_port
  printf '%s\n' "$sha" > "$root/release.sha256"
fi

if [[ ! -e "$root/src" || ! -e "$root/web" ]]; then
  extract_release
  for part in src web; do
    if [[ ! -e "$root/$part" ]]; then mv -T -- "$unpack/$part" "$root/$part"; fi
  done
fi

install -d -m 0700 "$root/private"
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
dc up -d --no-deps mail
dc up -d --wait --no-deps --force-recreate api
dc exec -T api node < deploy/verify-functional.cjs
dc up -d --no-deps --force-recreate web
curl -fsS --retry 8 --retry-connrefused "$url/api/v1/health/ready"
curl -fsS "$url/main.dart.js" | cmp - "$root/web/main.dart.js"
curl -fsS "$url/api/v1/trade-explorer/countries" | grep -q '"code":"EG"'
[[ $(dc port web 8080) == "127.0.0.1:$port" ]]
for service in db api mail; do
  [[ $(docker inspect -f '{{len .HostConfig.PortBindings}}' "$(dc ps -q "$service")") == 0 ]]
done
[[ $(restricted_ids) == "$restricted_before" ]]
echo 'Functional frontend and API ready on VPS loopback.'
