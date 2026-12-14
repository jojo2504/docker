#!/usr/bin/env bash
# Create one bounded custom-format PostgreSQL backup in backups/, validate it
# with pg_restore --list and record its SHA-256 checksum next to it.
#
#   bash scripts/backup.sh [NAME]      -> backups/NAME.dump + NAME.dump.sha256
#
# Source container: the Compose service postgres in project docker-delivery
# if it runs, otherwise the TD03-labelled container named postgres.
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
APP_ROOT_DIR="$(cd -- "$script_dir/.." && pwd -P)"
# shellcheck source=scripts/course-env.sh
. "$script_dir/course-env.sh"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

name="${1:-delivery-$(date -u +%Y%m%dT%H%M%SZ)}"
[[ "$name" =~ ^[A-Za-z0-9._-]{1,80}$ ]] || die "backup name must be [A-Za-z0-9._-], max 80 chars"

pg="$(docker ps -q --filter label=com.docker.compose.project=docker-delivery \
      --filter label=com.docker.compose.service=postgres | head -n1)"
if [[ -z "$pg" ]]; then
  pg="$(docker ps -q --filter name='^/postgres$' --filter label=course.lab=TD03 | head -n1)"
fi
[[ -n "$pg" ]] || die "no running course PostgreSQL container found"
printf 'source_container=%s (%s)\n' "$(docker inspect -f '{{.Name}}' "$pg")" "$pg"

backup_dir="$APP_ROOT_DIR/backups"
mkdir -p -- "$backup_dir"
chmod 0700 -- "$backup_dir" 2>/dev/null || true
dump="$backup_dir/$name.dump"
[[ ! -e "$dump" ]] || die "refusing to overwrite existing $dump"
tmp="$(mktemp "$backup_dir/.partial.XXXXXX")"
trap 'rm -f -- "$tmp"' EXIT

docker exec "$pg" pg_dump --username delivery --dbname delivery --format=custom > "$tmp"
[[ -s "$tmp" ]] || die "pg_dump produced an empty file"
docker exec -i "$pg" pg_restore --list < "$tmp" > /dev/null || die "archive is not listable"
mv -- "$tmp" "$dump"
trap - EXIT
chmod 0600 -- "$dump" 2>/dev/null || true
(cd "$backup_dir" && sha256sum -- "$name.dump" > "$name.dump.sha256")

printf 'backup_path=%s\n' "$dump"
printf 'size_bytes=%s\n' "$(stat -c %s -- "$dump")"
printf 'sha256=%s\n' "$(cut -d' ' -f1 "$dump.sha256")"
printf 'PASS backup: non-empty, listable custom-format archive with checksum\n'
