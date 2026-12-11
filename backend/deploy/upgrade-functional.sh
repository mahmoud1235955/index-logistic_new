#!/bin/bash
set -Eeuo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

[[ $EUID == 0 && $# == 4 ]]
archive=$1
archive_sha=$2
revision=$3
web_sha=$4
[[ $archive = /* && ! -L $archive && -f $archive ]]
[[ $archive_sha =~ ^[0-9a-f]{64}$ && $web_sha =~ ^[0-9a-f]{64}$ && $revision =~ ^[0-9a-f]{40}$ ]]
base=/srv/index-logistics-functional
private=$base/private
backend=$base/src/backend
config=$backend/deploy/staging-nginx.conf
web=$base/web
functional=http://127.0.0.1:18766
restricted=http://127.0.0.1:18765
project=index-logistics-functional
exec 9>/run/index-functional-frontend.lock
flock -n 9
exec 8>"$base/deploy.lock"
flock -n 8

dc() { docker compose --env-file "$private/compose.env" -p "$project" -f "$backend/compose.functional.yaml" "$@"; }
request() { curl --noproxy '*' -fsS --max-time 20 "$@"; }
ready() {
  request "$functional/api/v1/health/ready" >/dev/null &&
  request "$restricted/api/v1/health/ready" >/dev/null
}
stage=$(mktemp -d /var/tmp/index-functional-upgrade.XXXXXXXX)
backup=
changed=0
rollback() {
  local status=$?
  trap - EXIT HUP INT TERM
  if (( changed )); then
    if (
      cd "$backup" &&
      sha256sum --check --status SHA256SUMS &&
      mkdir "$stage/rollback-web" &&
      tar -xf web.tar -C "$stage/rollback-web" &&
      rsync -a --delay-updates --delete-delay "$stage/rollback-web/" "$web/" &&
      cat nginx.conf > "$config" &&
      dc -f "$backup/rollback-api.yaml" up -d --no-deps --no-build --wait api &&
      docker exec "$web_id" nginx -c /etc/nginx/staging.conf -s reload &&
      ready
    ); then
      printf 'Previous application restored. Additive schema changes retained.\n' >&2
    else
      printf 'Application rollback needs intervention. Backup %s\n' "$backup" >&2
    fi
    status=1
  fi
  rm -rf -- "$stage"
  exit "$status"
}
trap rollback EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

ready
for path in "$web" "$config" "$private"; do [[ $(realpath -- "$path") == "$path" ]]; done
api_id=$(dc ps -q api)
web_id=$(dc ps -q web)
db_id=$(dc ps -q db)
for id in "$api_id" "$web_id" "$db_id"; do [[ $id =~ ^[0-9a-f]{12,64}$ ]]; done
old_image=$(docker inspect --format '{{.Image}}' "$api_id")
[[ $old_image =~ ^sha256:[0-9a-f]{64}$ ]]
cp -- "$archive" "$stage/release.tar.gz"
printf '%s  %s\n' "$archive_sha" "$stage/release.tar.gz" | sha256sum --check -
tar --no-same-owner --no-same-permissions -xzf "$stage/release.tar.gz" -C "$stage"
[[ $(cat "$stage/source-revision.txt") == "$revision" ]]
printf '%s  %s\n' "$web_sha" "$stage/web/main.dart.js" | sha256sum --check -
test -s "$stage/web/index.html"
source_backend=$stage/src/backend
image=index-logistics-functional-upgrade:$revision
migration_image=index-logistics-functional-migration:$revision
docker build --target functional-runtime -t "$image" "$source_backend"
docker build --target migration -t "$migration_image" "$source_backend"

install -d -m 0700 "$private/upgrade-backups"
backup=$(mktemp -d "$private/upgrade-backups/$revision.XXXXXXXX")
old_tag=index-logistics-functional-rollback:$(basename "$backup")
docker image tag "$old_image" "$old_tag"
printf 'services:\n  api:\n    image: %s\n' "$old_tag" > "$backup/rollback-api.yaml"
tar -cpf "$backup/web.tar" -C "$web" .
tar --compare -f "$backup/web.tar" -C "$web"
cp "$config" "$backup/nginx.conf"
docker exec "$db_id" pg_dump -Fc -U index_functional_owner -d index_logistics_functional_test > "$backup/database.dump"
docker exec -i "$db_id" pg_restore --list < "$backup/database.dump" > "$backup/database.contents"
grep -q 'TABLE DATA' "$backup/database.contents"
(
  cd "$backup"
  sha256sum web.tar nginx.conf database.dump database.contents rollback-api.yaml > SHA256SUMS
  sha256sum --check SHA256SUMS
)
printf 'Rollback evidence %s\n' "$backup"

override=$private/upgrade-$revision.yaml
printf 'services:\n  api:\n    image: %s\n  migrate:\n    image: %s\n' "$image" "$migration_image" > "$override"
dc -f "$override" run --rm --no-deps migrate
changed=1
dc -f "$override" up -d --no-deps --no-build --wait api
cat "$source_backend/deploy/staging-nginx.conf" > "$config"
docker exec "$web_id" nginx -c /etc/nginx/staging.conf -t
docker exec "$web_id" nginx -c /etc/nginx/staging.conf -s reload
rsync -a --checksum --chown=root:root --chmod=D755,F644 --delay-updates --delete-delay "$stage/web/" "$web/"
for attempt in {1..20}; do
  if ready; then break; fi
  sleep 2
done
ready
request "$functional/api/v1/catalog/references?category=CAT-19" | grep -q '"data"'
[[ $(request "$functional/main.dart.js" | sha256sum | cut -d ' ' -f 1) == "$web_sha" ]]
changed=0
printf 'Functional staging release %s is serving.\n' "$revision"
