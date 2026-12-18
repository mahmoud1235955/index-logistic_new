#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export PATH=/usr/local/bin:/usr/bin:/bin
repository=s3:https://s3.us-east-005.backblazeb2.com/index-logistics-prod-backup/restic/
host=index-logistics-production
tag=production-postgres
runtime=${RUNTIME_DIRECTORY:?Run from the backup service}
credentials=${CREDENTIALS_DIRECTORY:?Systemd credentials are required}
export RESTIC_REPOSITORY="$repository"
export RESTIC_PASSWORD_FILE="$credentials/restic-password"
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
AWS_ACCESS_KEY_ID=$(<"$credentials/b2-id")
AWS_SECRET_ACCESS_KEY=$(<"$credentials/b2-key")
export PGSERVICEFILE=/etc/index-logistics/backup/pg_service.conf
export PGPASSFILE="$credentials/pgpass"

exec 9>"$runtime/repository.lock"
flock -w 60 9
restic() { command restic --no-cache -o s3.region=us-east-005 --retry-lock 2m "$@"; }

case ${1:-} in
  backup)
    : "${EXPECTED_PRODUCTION_DB:?Configure the production database name}"
    target=$(psql -XAt -v ON_ERROR_STOP=1 'service=index_logistics_production' -c 'select current_database()')
    [[ $target == "$EXPECTED_PRODUCTION_DB" && $target != *staging* && $target != *fixture* && $target != *rehearsal* ]] ||
      { echo 'Configured database did not match the approved production database.' >&2; exit 1; }

    dump_dir=$(mktemp -d "$runtime/dump.XXXXXXXX")
    trap 'rm -rf -- "$dump_dir"' EXIT
    pg_dump --format=custom --no-owner --no-privileges       --file="$dump_dir/database.dump" 'service=index_logistics_production'
    pg_restore --list "$dump_dir/database.dump" >/dev/null
    (
      cd "$dump_dir"
      sha256sum database.dump > SHA256SUMS
    )
    # Read a complete dump through stdin under a stable snapshot path.
    tar -C "$dump_dir" -cf "$dump_dir/archive.tar" database.dump SHA256SUMS
    restic backup --host "$host" --tag "$tag" --stdin --stdin-filename postgresql.tar < "$dump_dir/archive.tar"
    ;;
  retention-plan)
    restic forget --host "$host" --tag "$tag" --group-by host,tags       --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --dry-run
    ;;
  retention)
    [[ -f /etc/index-logistics/backup/retention.approved ]] ||
      { echo 'Retention execution is awaiting owner approval.' >&2; exit 1; }
    restic forget --host "$host" --tag "$tag" --group-by host,tags       --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
    restic check
    ;;
  *)
    echo 'Expected backup, retention-plan, or retention.' >&2
    exit 2
    ;;
esac
