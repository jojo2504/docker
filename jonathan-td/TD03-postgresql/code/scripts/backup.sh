#!/usr/bin/env bash
set -Eeuo pipefail
# Create a bounded custom-format PostgreSQL backup, validate it, record its checksum.
# Usage: bash scripts/backup.sh [name]   -> backups/<name>.dump + backups/<name>.dump.sha256
# The dump is written to ignored backups/ and is never printed or committed.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

name="${1:-backup-$(date -u +%Y%m%dT%H%M%SZ)}"
[[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "STOP: invalid backup name" >&2; exit 2; }

# Compose stack first (TD04+), then the TD03 docker-run container.
pg="${PG_CONTAINER:-$(docker compose -p "$COURSE_COMPOSE_PROJECT" ps -q postgres 2>/dev/null || true)}"
pg="${pg:-postgres}"
docker exec "$pg" pg_isready -h 127.0.0.1 -U delivery -d delivery >/dev/null

umask 077
mkdir -p backups
git check-ignore -q backups/x.dump || { echo "STOP: backups/ is not ignored by Git" >&2; exit 1; }
out="backups/$name.dump"
[[ ! -e "$out" ]] || { echo "STOP: $out already exists; refusing to overwrite" >&2; exit 1; }

tmp="$out.partial"
trap 'rm -f -- "$tmp"' ERR
# timeout bounds a hung server; -Fc = compressed custom format usable by pg_restore.
timeout 300 docker exec "$pg" pg_dump -U delivery -d delivery --format=custom --no-owner > "$tmp"
mv -- "$tmp" "$out"
trap - ERR

test -s "$out"
entries="$(docker exec -i "$pg" pg_restore --list < "$out" | grep -c ' TABLE DATA ' || true)"
[[ "$entries" -ge 1 ]] || { echo "STOP: archive lists no table data" >&2; exit 1; }
(cd backups && sha256sum "$name.dump" > "$name.dump.sha256")
printf 'backup=%s bytes=%s table_data_entries=%s sha256=%s\n' \
    "$out" "$(stat -c %s "$out")" "$entries" "$(cut -d' ' -f1 "backups/$name.dump.sha256")"
