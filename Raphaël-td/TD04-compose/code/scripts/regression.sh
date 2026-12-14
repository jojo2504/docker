#!/usr/bin/env bash
# Persistence + identity + isolation regression for the running Compose stack.
# Returns nonzero on the first failed check.
#
# Inputs (environment):
#   DELIVERY_API_IMAGE  expected API digest (default: release.env). The API is
#                       recreated with exactly this image.
#   EXPECTED_GIT_SHA    expected /version git_sha (default: the image's OCI
#                       org.opencontainers.image.revision label)
#   COURSE_HTTP_PORT    loopback proxy port (default: .env or 8080)
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
APP_ROOT_DIR="$(cd -- "$script_dir/.." && pwd -P)"
PROJECT=docker-delivery
cd "$APP_ROOT_DIR"

fail() { printf 'FAIL regression: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok   %s\n' "$*"; }

if [[ -z "${DELIVERY_API_IMAGE:-}" ]]; then
  set -a; . ./release.env; set +a
fi
export DELIVERY_API_IMAGE
case "$DELIVERY_API_IMAGE" in
  ghcr.io/*@sha256:*) ;;
  *) fail "DELIVERY_API_IMAGE is not an immutable GHCR digest: $DELIVERY_API_IMAGE" ;;
esac
if [[ -z "${COURSE_HTTP_PORT:-}" && -f .env ]]; then
  COURSE_HTTP_PORT="$(sed -n 's/^COURSE_HTTP_PORT=//p' .env | tail -n1)"
fi
export COURSE_HTTP_PORT="${COURSE_HTTP_PORT:-8080}"
base_url="http://127.0.0.1:${COURSE_HTTP_PORT}"

compose() { docker compose -p "$PROJECT" "$@"; }
json_field() { python3 -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]])' "$1" "$2"; }

expected_sha="${EXPECTED_GIT_SHA:-}"
if [[ -z "$expected_sha" ]]; then
  expected_sha="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$DELIVERY_API_IMAGE")"
fi
[[ "$expected_sha" =~ ^[a-f0-9]{40}$ ]] || fail "expected Git SHA is not a full 40-char SHA: '$expected_sha'"

# 1. Isolation: only the proxy publishes, and only on loopback.
for svc in postgres delivery-api; do
  id="$(compose ps -q "$svc")"; [[ -n "$id" ]] || fail "$svc is not running"
  [[ "$(docker inspect -f '{{json .HostConfig.PortBindings}}' "$id")" == '{}' ]] \
    || fail "$svc has a host port binding"
done
proxy_id="$(compose ps -q proxy)"; [[ -n "$proxy_id" ]] || fail "proxy is not running"
bind_ips="$(docker inspect -f '{{range $p,$b := .HostConfig.PortBindings}}{{range $b}}{{.HostIp}} {{end}}{{end}}' "$proxy_id")"
[[ "$bind_ips" == "127.0.0.1 " ]] || fail "proxy binding is not loopback-only: '$bind_ips'"
pass "isolation: postgres/api unpublished, proxy bound to 127.0.0.1 only"

# 2. Create a fresh marker through the proxy.
marker="regression-$(date -u +%Y%m%dT%H%M%SZ)-$RANDOM"
created="$(curl --fail --silent --show-error --max-time 10 \
  -H 'Content-Type: application/json' -d "{\"name\":\"$marker\"}" "$base_url/api/items")" \
  || fail "POST /api/items failed"
item_id="$(json_field "$created" id)"
pass "created item id=$item_id name=$marker"

# 3. Recreate the API with the expected digest; data must survive.
old_api="$(compose ps -q delivery-api)"
compose up --detach --no-build --no-deps --force-recreate \
  --wait --wait-timeout 90 delivery-api >/dev/null 2>&1 || fail "API recreation did not become healthy"
new_api="$(compose ps -q delivery-api)"
[[ -n "$new_api" && "$new_api" != "$old_api" ]] || fail "API container was not replaced"
running_image="$(docker inspect -f '{{.Config.Image}}' "$new_api")"
[[ "$running_image" == "$DELIVERY_API_IMAGE" ]] || fail "running image $running_image != expected $DELIVERY_API_IMAGE"
pass "API recreated ${old_api:0:12} -> ${new_api:0:12} with expected digest"

ready=false
for _ in $(seq 1 30); do
  if curl --fail --silent --max-time 3 "$base_url/readyz" >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
[[ "$ready" == true ]] || fail "readiness did not recover through the proxy after recreation"

fetched="$(curl --fail --silent --show-error --max-time 10 "$base_url/api/items/$item_id")" \
  || fail "GET /api/items/$item_id failed after recreation"
[[ "$(json_field "$fetched" name)" == "$marker" ]] || fail "item $item_id lost or changed after recreation"
pass "item id=$item_id survived API recreation"

# 4. TD3 historical marker still present (data predates this run).
if [[ -f evidence/TD03/markers.env ]]; then
  # shellcheck disable=SC1091
  . evidence/TD03/markers.env
  td3="$(curl --fail --silent --show-error --max-time 10 "$base_url/api/items/$api_item_id")" \
    || fail "TD3 API item $api_item_id missing"
  [[ "$(json_field "$td3" name)" == td03-api-marker ]] || fail "TD3 API item changed"
  pass "TD3 marker item id=$api_item_id still present"
fi

# 5. Release identity.
version="$(curl --fail --silent --show-error --max-time 10 "$base_url/version")"
observed_sha="$(json_field "$version" git_sha)"
[[ "$observed_sha" == "$expected_sha" ]] || fail "git_sha expected $expected_sha observed $observed_sha"
pass "release identity git_sha=$observed_sha"

printf 'PASS regression: item_id=%s image=%s git_sha=%s\n' "$item_id" "$DELIVERY_API_IMAGE" "$observed_sha"
