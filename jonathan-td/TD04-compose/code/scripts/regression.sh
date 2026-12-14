#!/usr/bin/env bash
set -Eeuo pipefail
# Regression for the running Compose stack. Exits nonzero on the first failed check.
#  1. identity  : running API image == DELIVERY_API_IMAGE (env, else release.env);
#                 /version.git_sha == EXPECTED_GIT_SHA (env, else the image's OCI revision)
#  2. behaviour : healthz / readyz / version through the proxy
#  3. isolation : only the proxy publishes, and only on 127.0.0.1; API/DB publish nothing
#  4. data      : TD03 markers (evidence/TD03/source-rows.txt) still readable via the API
#  5. persistence: create an item, recreate the API container, read the item back
#                 from the new container (new ID).

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

project="$COURSE_COMPOSE_PROJECT"
base="http://127.0.0.1:${COURSE_HTTP_PORT:-8080}"
if [[ -z "${DELIVERY_API_IMAGE:-}" ]]; then
    set -a; . ./release.env; set +a
fi
export DELIVERY_API_IMAGE
case "$DELIVERY_API_IMAGE" in ghcr.io/*@sha256:*) ;; *) echo "FAIL: DELIVERY_API_IMAGE is not a GHCR digest" >&2; exit 1;; esac

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok   %s\n' "$*"; }
api_id() { docker compose -p "$project" ps -q delivery-api; }
json() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }

# 1. identity
id="$(api_id)"; [[ -n "$id" ]] || fail "delivery-api is not running"
running="$(docker inspect --format '{{.Config.Image}}' "$id")"
[[ "$running" == "$DELIVERY_API_IMAGE" ]] || fail "running image $running != expected $DELIVERY_API_IMAGE"
pass "running image is $DELIVERY_API_IMAGE"
expected_sha="${EXPECTED_GIT_SHA:-$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$DELIVERY_API_IMAGE")}"
[[ "$expected_sha" =~ ^[a-f0-9]{40}$ ]] || fail "expected Git SHA is not a full 40-char SHA: $expected_sha"
observed_sha="$(curl -fsS --max-time 5 "$base/version" | json git_sha)"
[[ "$observed_sha" == "$expected_sha" ]] || fail "/version git_sha expected $expected_sha, observed $observed_sha"
pass "/version git_sha $observed_sha"

# 2. behaviour
[[ "$(curl -fsS --max-time 5 "$base/healthz" | json status)" == ok ]] || fail "/healthz"
[[ "$(curl -fsS --max-time 5 "$base/readyz" | json status)" == ready ]] || fail "/readyz"
pass "healthz ok, readyz ready"

# 3. isolation
proxy_ports="$(docker inspect --format '{{json .HostConfig.PortBindings}}' "$(docker compose -p "$project" ps -q proxy)")"
[[ "$proxy_ports" == '{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"'"${COURSE_HTTP_PORT:-8080}"'"}]}' ]] \
    || fail "proxy publication is not loopback-only: $proxy_ports"
for svc in delivery-api postgres; do
    b="$(docker inspect --format '{{json .HostConfig.PortBindings}}' "$(docker compose -p "$project" ps -q "$svc")")"
    [[ "$b" == '{}' || "$b" == 'null' ]] || fail "$svc publishes host ports: $b"
done
pass "only proxy published, on 127.0.0.1"

# 4. TD03 markers
if [[ -s evidence/TD03/source-rows.txt ]]; then
    while IFS='|' read -r mid mname _; do
        got="$(curl -fsS --max-time 5 "$base/api/items/$mid" | json name)" || fail "marker $mid unreadable"
        [[ "$got" == "$mname" ]] || fail "marker $mid name $got != $mname"
    done < evidence/TD03/source-rows.txt
    pass "TD03 markers present ($(wc -l < evidence/TD03/source-rows.txt) rows)"
fi

# 5. persistence across API container replacement
name="regression-$(date -u +%Y%m%dT%H%M%SZ)-$$"
new_id="$(curl -fsS --max-time 5 -H 'Content-Type: application/json' \
    -d "{\"name\":\"$name\"}" "$base/api/items" | json id)"
before="$(api_id)"
docker compose -p "$project" up --detach --no-build --no-deps --force-recreate \
    --wait --wait-timeout 120 delivery-api >/dev/null 2>&1 || fail "API recreation did not become healthy"
after="$(api_id)"
[[ "$before" != "$after" ]] || fail "API container was not replaced"
[[ "$(docker inspect --format '{{.Config.Image}}' "$after")" == "$DELIVERY_API_IMAGE" ]] || fail "recreated API runs another image"
for _ in $(seq 20); do curl -fsS --max-time 5 -o /dev/null "$base/readyz" && break; sleep 1; done
got="$(curl -fsS --max-time 5 "$base/api/items/$new_id" | json name)" || fail "item $new_id lost after API replacement"
[[ "$got" == "$name" ]] || fail "item $new_id changed: $got"
pass "item $new_id survived API replacement (${before:0:12} -> ${after:0:12})"

echo "PASS: identity, behaviour, isolation, TD03 data and persistence regression succeeded"
