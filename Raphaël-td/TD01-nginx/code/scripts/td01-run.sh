#!/usr/bin/env bash
# TD1: recreate one named, labelled web container from the digest-pinned image.
# Replayable from a fresh Bash shell: it loads the course pins itself.
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/course-env.sh
. "$script_dir/course-env.sh"

case "$NGINX_IMAGE" in
  *@sha256:*) ;;
  *) echo "ERROR: NGINX_IMAGE must be digest-pinned" >&2; exit 1 ;;
esac

# Course default is loopback 8080. On this laptop Windows port 8080 is owned by
# an unrelated Oracle TNS listener, so COURSE_HTTP_PORT may override the host
# side only (loopback is never relaxed). The container port stays 8080.
host_port="${COURSE_HTTP_PORT:-8080}"
case "$host_port" in
  ''|*[!0-9]*) echo "ERROR: COURSE_HTTP_PORT must be numeric" >&2; exit 1 ;;
esac

# Refuse to touch an existing object we cannot prove is ours.
if docker container inspect td01-web >/dev/null 2>&1; then
  lab="$(docker container inspect --format '{{index .Config.Labels "course.lab"}}' td01-web)"
  echo "ERROR: container td01-web already exists (course.lab=${lab:-none}); inspect it before removing" >&2
  exit 1
fi

docker run --detach \
  --name td01-web \
  --label course.lab=TD01 \
  --label course.environment=course-lab \
  --restart no \
  --platform "$COURSE_IMAGE_PLATFORM" \
  --publish "127.0.0.1:${host_port}:8080" \
  "$NGINX_IMAGE"
