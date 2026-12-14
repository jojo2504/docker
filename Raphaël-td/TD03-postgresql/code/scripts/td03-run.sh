#!/usr/bin/env bash
# TD3: private PostgreSQL + API on a labelled user-defined bridge, explicit
# docker-run definitions. No host port is published for either service.
# Requires: scripts/bootstrap.sh (volumes + secret) and release.env (digest).
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
APP_ROOT_DIR="$(cd -- "$script_dir/.." && pwd -P)"
# shellcheck source=scripts/course-env.sh
. "$script_dir/course-env.sh"
set -a; . "$APP_ROOT_DIR/release.env"; set +a

NETWORK=td03-private
PG_VOLUME=docker-delivery_pgdata
SECRET_VOLUME=docker-delivery_course-secret
SECRET_FILE=/run/secrets/postgres_password.txt
LABELS=(--label course.lab=TD03 --label "course.environment=$COURSE_ENVIRONMENT_LABEL")

die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

case "$DELIVERY_API_IMAGE" in
  ghcr.io/*@sha256:*) ;;
  *) die "DELIVERY_API_IMAGE must be the TD2 GHCR digest" ;;
esac
for v in "$PG_VOLUME" "$SECRET_VOLUME"; do
  [[ "$(docker volume inspect --format '{{index .Labels "course.environment"}}' "$v" 2>/dev/null)" == "$COURSE_ENVIRONMENT_LABEL" ]] \
    || die "volume $v missing or not labelled; run scripts/bootstrap.sh"
done
for c in postgres delivery-api; do
  if docker container inspect "$c" >/dev/null 2>&1; then
    die "container $c already exists (lab=$(docker inspect --format '{{index .Config.Labels "course.lab"}}' "$c")); remove only after checking labels"
  fi
done

if docker network inspect "$NETWORK" >/dev/null 2>&1; then
  [[ "$(docker network inspect --format '{{index .Labels "course.lab"}}' "$NETWORK")" == TD03 ]] \
    || die "network $NETWORK exists but is not labelled TD03"
else
  docker network create --driver bridge "${LABELS[@]}" "$NETWORK" >/dev/null
  echo "created network $NETWORK"
fi

docker run --detach --name postgres --hostname postgres \
  "${LABELS[@]}" \
  --network "$NETWORK" --network-alias postgres \
  --memory 512m --cpus 1.0 --pids-limit 200 \
  --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
  --env "POSTGRES_PASSWORD_FILE=$SECRET_FILE" \
  --mount "type=volume,source=$PG_VOLUME,target=/var/lib/postgresql/data" \
  --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets,readonly" \
  --mount "type=bind,source=$APP_ROOT_DIR/db/init/001-schema.sql,target=/docker-entrypoint-initdb.d/001-schema.sql,readonly" \
  "$POSTGRES_IMAGE"

printf 'waiting for PostgreSQL readiness'
for _ in $(seq 1 60); do
  if docker exec postgres pg_isready --username delivery --dbname delivery --host 127.0.0.1 >/dev/null 2>&1; then
    ready=1; break
  fi
  printf '.'; sleep 1
done
echo
[[ "${ready:-0}" == 1 ]] || die "PostgreSQL did not become ready"

docker run --detach --name delivery-api --hostname delivery-api \
  "${LABELS[@]}" \
  --network "$NETWORK" --network-alias delivery-api \
  --memory 256m --cpus 0.5 --pids-limit 100 \
  --group-add 20001 \
  --env APP_ENVIRONMENT=course-lab \
  --env DATABASE_HOST=postgres --env DATABASE_PORT=5432 \
  --env POSTGRES_DB=delivery --env POSTGRES_USER=delivery \
  --env "POSTGRES_PASSWORD_FILE=$SECRET_FILE" \
  --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets,readonly" \
  "$DELIVERY_API_IMAGE"

# Pre-pull the pinned peer image so a pull problem is not mistaken for an
# API readiness failure (observed once: errors were hidden by the loop).
docker image inspect "$CURL_IMAGE" >/dev/null 2>&1 || docker pull --quiet "$CURL_IMAGE" >/dev/null

printf 'waiting for API readiness (private peer check)'
last_error=""
for _ in $(seq 1 60); do
  if last_error="$(docker run --rm --network "$NETWORK" "${LABELS[@]}" "$CURL_IMAGE" \
      --fail --silent --show-error --max-time 3 http://delivery-api:8000/readyz 2>&1)"; then
    echo; echo "PASS td03-run: postgres and delivery-api ready on $NETWORK (no host ports)"; exit 0
  fi
  printf '.'; sleep 2
done
echo; printf 'last peer error: %s\n' "$last_error" >&2
die "API did not become ready"
