#!/usr/bin/env bash
set -euo pipefail

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"

# Never replace an existing container without inspecting it first.
if docker container inspect td01-web >/dev/null 2>&1; then
    docker container inspect --format 'name={{.Name}} labels={{json .Config.Labels}} ports={{json .HostConfig.PortBindings}} state={{.State.Status}}' td01-web
    printf '%s\n' 'td01-web already exists; inspect its ownership before removing or reusing it.' >&2
    exit 1
fi

docker run --detach \
    --name td01-web \
    --platform "$COURSE_IMAGE_PLATFORM" \
    --label course.lab=TD01 \
    --label course.environment=course-lab \
    --restart=no \
    --publish 127.0.0.1:8080:8080 \
    "$NGINX_IMAGE"
