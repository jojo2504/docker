#!/usr/bin/env bash
# Prepare only the labelled course resources: the PostgreSQL data volume and
# the Docker-owned password-file volume. Never prints the password.
#
#   docker-delivery_pgdata         PostgreSQL data directory
#   docker-delivery_course-secret  /run/secrets/postgres_password.txt
#                                  owner 70 (postgres in postgres:alpine),
#                                  group 20001 (API secret-reader), mode 0440
#
# Idempotent: existing objects are reused only when their labels prove they
# belong to this course project; a foreign object with the same name stops it.
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/course-env.sh
. "$script_dir/course-env.sh"

PG_VOLUME=docker-delivery_pgdata
SECRET_VOLUME=docker-delivery_course-secret
SECRET_NAME=postgres_password.txt
POSTGRES_UID=70
SECRET_GID=20001
# Host copy lives on the Linux filesystem (WSL/ext4) so mode 0600 is real;
# /mnt/c (drvfs) cannot enforce POSIX modes. Outside the Git work tree.
HOST_SECRET_DIR="${COURSE_SECRET_DIR:-$HOME/.config/docker-delivery/secrets}"
HOST_SECRET="$HOST_SECRET_DIR/$SECRET_NAME"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

ensure_volume() {
  local name="$1" env
  if docker volume inspect "$name" >/dev/null 2>&1; then
    env="$(docker volume inspect --format '{{index .Labels "course.environment"}}' "$name")"
    [[ "$env" == "$COURSE_ENVIRONMENT_LABEL" ]] \
      || die "volume $name exists without course.environment=$COURSE_ENVIRONMENT_LABEL; not mine, stopping"
    printf 'reuse volume %s (labels verified)\n' "$name"
  else
    docker volume create \
      --label course.lab=TD03 \
      --label "course.environment=$COURSE_ENVIRONMENT_LABEL" \
      --label course.project=docker-delivery \
      "$name" >/dev/null
    printf 'created volume %s\n' "$name"
  fi
}

docker info >/dev/null 2>&1 || die "Docker daemon unavailable"
ensure_volume "$PG_VOLUME"
ensure_volume "$SECRET_VOLUME"

# 1. Host copy: generate once, mode 0600, never echoed.
umask 077
mkdir -p -- "$HOST_SECRET_DIR"
chmod 0700 -- "$HOST_SECRET_DIR"
if [[ ! -s "$HOST_SECRET" ]]; then
  python3 -c 'import secrets; print(secrets.token_urlsafe(32), end="")' > "$HOST_SECRET"
  printf 'generated new password file (value not shown)\n'
else
  printf 'reuse existing host password file (value not shown)\n'
fi
chmod 0600 -- "$HOST_SECRET"
[[ "$(stat -c '%a' -- "$HOST_SECRET")" == 600 ]] || die "host secret is not mode 0600"

# 2. Copy into the Docker-owned volume via stdin (no argv, no image layer).
docker run --rm -i --network none --user 0 \
  --label course.lab=TD03 --label "course.environment=$COURSE_ENVIRONMENT_LABEL" \
  --mount "type=volume,source=$SECRET_VOLUME,target=/secret" \
  "$POSTGRES_IMAGE" sh -euc "
    cat > /secret/.incoming
    test -s /secret/.incoming
    chown $POSTGRES_UID:$SECRET_GID /secret/.incoming
    chmod 0440 /secret/.incoming
    mv -f /secret/.incoming /secret/$SECRET_NAME
    chown 0:0 /secret && chmod 0755 /secret
    stat -c 'volume file: %n owner=%u:%g mode=%a size>0' /secret/$SECRET_NAME
  " < "$HOST_SECRET"

# 2b. Data volume root owned by the postgres UID so PostgreSQL can run
#     non-root from the first start (TD5: no chown capability needed).
docker run --rm --network none --user 0 \
  --mount "type=volume,source=$PG_VOLUME,target=/data" \
  "$POSTGRES_IMAGE" sh -euc "chown $POSTGRES_UID:$POSTGRES_UID /data && chmod 0700 /data && stat -c 'data volume root: owner=%u:%g mode=%a' /data"

# 3. Readability as the real consumers, without displaying the value.
docker run --rm --network none --user "$POSTGRES_UID:$POSTGRES_UID" \
  --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets,readonly" \
  "$POSTGRES_IMAGE" sh -c "test -r /run/secrets/$SECRET_NAME && echo 'readable as postgres uid 70: yes'"
docker run --rm --network none --user 10001:10001 --group-add "$SECRET_GID" \
  --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets,readonly" \
  "$POSTGRES_IMAGE" sh -c "test -r /run/secrets/$SECRET_NAME && echo 'readable as api uid 10001 + group 20001: yes'"
if docker run --rm --network none --user 10001:10001 \
  --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets,readonly" \
  "$POSTGRES_IMAGE" sh -c "test -r /run/secrets/$SECRET_NAME" 2>/dev/null; then
  die "secret is readable without the secret-reader group"
fi
printf 'unreadable as uid 10001 without group 20001: confirmed\n'
printf 'PASS bootstrap: labelled volumes ready, secret value never displayed\n'
