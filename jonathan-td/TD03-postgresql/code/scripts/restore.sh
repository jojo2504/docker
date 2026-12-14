#!/usr/bin/env bash
set -Eeuo pipefail
# Verify a backup checksum and restore it into a SEPARATE disposable PostgreSQL
# (new volume, no network, no port). Never touches the working database.
# Usage: bash scripts/restore.sh backups/<name>.dump [expected-rows-file]
# Prints the restored rows. With an expected-rows file (output of
# `psql -At -c "SELECT id, name, created_at FROM items ORDER BY id"` on the
# source), the rows must match exactly. The disposable target is removed only
# after every check passed; on any failure it is kept for diagnosis.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

dump="${1:?usage: restore.sh backups/<name>.dump [expected-rows-file]}"
expected="${2:-}"
target=restore-check
volume=restore-check-data
labels=(--label course.lab=restore-check --label course.environment=course-lab)

test -s "$dump"
(cd "$(dirname -- "$dump")" && sha256sum --check "$(basename -- "$dump").sha256")

for kind in container volume; do
    name=$target; [[ $kind == volume ]] && name=$volume
    if docker "$kind" inspect "$name" >/dev/null 2>&1; then
        echo "STOP: $kind $name already exists; inspect it before reuse" >&2; exit 1
    fi
done

docker volume create "${labels[@]}" "$volume" >/dev/null
# trust auth is acceptable only because this target has --network none and is
# removed after the check; it holds a copy of synthetic course data.
docker run --detach --name "$target" "${labels[@]}" \
    --platform "$COURSE_IMAGE_PLATFORM" --network none \
    --memory 256m --cpus 0.5 --pids-limit 100 \
    --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
    --env POSTGRES_HOST_AUTH_METHOD=trust \
    --mount "type=volume,source=$volume,target=/var/lib/postgresql/data" \
    "$POSTGRES_IMAGE" >/dev/null

for _ in $(seq 60); do
    # No network: only the Unix socket exists; wait for the final server (pid 1).
    if docker exec "$target" sh -c 'pg_isready -U delivery -d delivery >/dev/null && [ "$(head -1 /var/lib/postgresql/data/postmaster.pid 2>/dev/null)" = 1 ]'; then break; fi
    sleep 1
done

start=$(date +%s.%N)
docker exec -i "$target" pg_restore -U delivery -d delivery --no-owner --exit-on-error < "$dump"
end=$(date +%s.%N)
printf 'restore_elapsed_seconds=%.2f\n' "$(echo "$end - $start" | bc)"

restored="$(docker exec "$target" psql -U delivery -d delivery -At \
    -c "SELECT id, name, created_at FROM items ORDER BY id;")"
printf '%s\n' "$restored"
docker inspect --format 'restore_target network={{.HostConfig.NetworkMode}} ports={{json .HostConfig.PortBindings}}' "$target"

if [[ -n "$expected" ]]; then
    if ! diff <(cat -- "$expected") <(printf '%s\n' "$restored"); then
        echo "FAIL: restored rows differ from $expected; keeping $target for diagnosis" >&2
        exit 1
    fi
    echo "PASS: restored rows match $expected"
fi

docker inspect -f '{{index .Config.Labels "course.lab"}}' "$target" | grep -qx restore-check
docker rm -f "$target" >/dev/null
docker volume inspect -f '{{index .Labels "course.lab"}}' "$volume" | grep -qx restore-check
docker volume rm "$volume" >/dev/null
echo "removed disposable $target and $volume"
