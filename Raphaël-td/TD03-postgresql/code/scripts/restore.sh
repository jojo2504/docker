#!/usr/bin/env bash
# Verify a backup's checksum, then restore it into a SEPARATE disposable
# PostgreSQL container + new volume (no network, no host port). The working
# database is never touched.
#
#   bash scripts/restore.sh backups/NAME.dump [--query SQL] [--cleanup]
#
# --query   SQL run against the restored database after restore (read-only use)
# --cleanup remove the disposable container and volume, only after success
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/course-env.sh
. "$script_dir/course-env.sh"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

(($# >= 1)) || die "usage: restore.sh backups/NAME.dump [--query SQL] [--cleanup]"
dump="$1"; shift
query=""; cleanup=false
while (($#)); do
  case "$1" in
    --query) query="${2:?--query needs SQL}"; shift 2 ;;
    --cleanup) cleanup=true; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -f "$dump" && ! -L "$dump" && "$dump" == *.dump ]] || die "backup must be a regular .dump file"
[[ -f "$dump.sha256" ]] || die "checksum sidecar $dump.sha256 missing"
(cd "$(dirname -- "$dump")" && sha256sum --check -- "$(basename -- "$dump").sha256") \
  || die "checksum mismatch: refusing to restore"

stamp="$(date -u +%Y%m%dt%H%M%Sz)"
target="restore-test-$stamp"
volume="docker-delivery_restore-test-$stamp"
labels=(--label course.lab=RESTORE-TEST --label "course.environment=$COURSE_ENVIRONMENT_LABEL")

docker volume create "${labels[@]}" "$volume" >/dev/null
docker run --detach --name "$target" "${labels[@]}" \
  --network none \
  --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
  --env POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password.txt \
  --mount "type=volume,source=$volume,target=/var/lib/postgresql/data" \
  --mount type=volume,source=docker-delivery_course-secret,target=/run/secrets,readonly \
  "$POSTGRES_IMAGE" >/dev/null
printf 'restore_target=%s volume=%s network=none\n' "$target" "$volume"

for _ in $(seq 1 60); do
  docker exec "$target" pg_isready --host 127.0.0.1 --username delivery --dbname delivery >/dev/null 2>&1 && break
  sleep 1
done
docker exec "$target" pg_isready --host 127.0.0.1 --username delivery --dbname delivery >/dev/null \
  || die "disposable target did not start; kept $target for inspection"

start_ns="$(date +%s%N)"
docker exec -i "$target" pg_restore --username delivery --dbname delivery \
  --no-owner --exit-on-error < "$dump" \
  || die "pg_restore failed; kept $target and $volume for inspection"
end_ns="$(date +%s%N)"
printf 'restore_elapsed_ms=%s\n' "$(( (end_ns - start_ns) / 1000000 ))"

docker exec "$target" psql --username delivery --dbname delivery -At \
  -c "SELECT 'restored_items=' || count(*) FROM items"
if [[ -n "$query" ]]; then
  docker exec "$target" psql --username delivery --dbname delivery -At -c "$query"
fi

if [[ "$cleanup" == true ]]; then
  [[ "$(docker inspect -f '{{index .Config.Labels "course.lab"}}' "$target")" == RESTORE-TEST ]] || die "label check failed"
  docker rm -f "$target" >/dev/null
  docker volume rm "$volume" >/dev/null
  printf 'cleanup: removed %s and %s only\n' "$target" "$volume"
fi
printf 'PASS restore: checksum verified, archive restored into disposable target\n'
