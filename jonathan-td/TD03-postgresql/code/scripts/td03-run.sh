#!/usr/bin/env bash
set -Eeuo pipefail
# TD03: run PostgreSQL and the API (by registry digest) on a private bridge.
# No host port is published. Run scripts/bootstrap.sh first.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"
set -a; . ./release.env; set +a
case "$DELIVERY_API_IMAGE" in ghcr.io/*@sha256:*) ;; *) echo 'STOP: release.env needs a GHCR digest' >&2; exit 1;; esac

NETWORK=td03-private
SECRET_FILE=/run/secrets/postgres_password.txt
labels=(--label course.lab=TD03 --label course.environment=course-lab)

for name in postgres delivery-api; do
    if docker container inspect "$name" >/dev/null 2>&1; then
        docker container inspect --format '{{.Name}} {{json .Config.Labels}}' "$name" >&2
        echo "STOP: $name already exists; inspect it before removing or reusing it" >&2
        exit 1
    fi
done

docker run --detach --name postgres "${labels[@]}" \
    --platform "$COURSE_IMAGE_PLATFORM" \
    --network "$NETWORK" \
    --restart unless-stopped \
    --memory 512m --cpus 1.0 --pids-limit 200 \
    --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
    --env POSTGRES_PASSWORD_FILE="$SECRET_FILE" \
    --mount type=volume,source=docker-delivery_pgdata,target=/var/lib/postgresql/data \
    --mount type=volume,source=docker-delivery_course-secret,target=/run/secrets,readonly \
    --mount "type=bind,source=$APP_ROOT/db/init/001-schema.sql,target=/docker-entrypoint-initdb.d/001-schema.sql,readonly" \
    "$POSTGRES_IMAGE"

# Ready = accepting TCP connections. The init-time temporary server listens on
# the Unix socket only, so -h 127.0.0.1 avoids a false early "ready".
for _ in $(seq 60); do
    if docker exec postgres pg_isready -h 127.0.0.1 -U delivery -d delivery >/dev/null 2>&1; then break; fi
    sleep 1
done
docker exec postgres pg_isready -h 127.0.0.1 -U delivery -d delivery

docker run --detach --name delivery-api "${labels[@]}" \
    --platform "$COURSE_IMAGE_PLATFORM" \
    --network "$NETWORK" \
    --restart unless-stopped \
    --memory 256m --cpus 0.5 --pids-limit 100 \
    --group-add 20001 \
    --env DATABASE_HOST=postgres --env DATABASE_PORT=5432 \
    --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
    --env POSTGRES_PASSWORD_FILE="$SECRET_FILE" \
    --mount type=volume,source=docker-delivery_course-secret,target=/run/secrets,readonly \
    "$DELIVERY_API_IMAGE"

for _ in $(seq 30); do
    status="$(docker inspect --format '{{.State.Health.Status}}' delivery-api)"
    [[ "$status" == healthy ]] && break
    sleep 2
done
docker inspect --format '{{.Name}} health={{.State.Health.Status}} image={{.Config.Image}}' delivery-api
