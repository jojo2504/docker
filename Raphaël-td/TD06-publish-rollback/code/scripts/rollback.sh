#!/usr/bin/env bash
# Roll the API back to the recorded previous immutable release.
#
#   bash scripts/rollback.sh
#
# Requires deploy/state/current-image and previous-image (both GHCR digests).
# Pulls and activates PREVIOUS (no build, no restart-only "rollback"), checks
# its OCI revision against /version, runs smoke + regression + runtime
# contract, and only then swaps the state files. Database volumes untouched;
# an image rollback does not roll back data.
set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
APP_ROOT_DIR="$(cd -- "$script_dir/.." && pwd -P)"
cd "$APP_ROOT_DIR"
PROJECT=docker-delivery
STATE_DIR="$APP_ROOT_DIR/deploy/state"
DIGEST_RE='^ghcr\.io/[a-z0-9._/-]+@sha256:[a-f0-9]{64}$'

die() { printf 'ERROR: %s\n' "$*" >&2; exit "${2:-2}"; }
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" | tee -a "$STATE_DIR/history.log"; }
write_state() { local tmp; tmp="$(mktemp "$STATE_DIR/.$1.XXXXXX")"; printf '%s\n' "$2" > "$tmp"; mv -f -- "$tmp" "$STATE_DIR/$1"; }

(($# == 0)) || die "rollback.sh takes no arguments; it uses the recorded previous-image"
if [[ -z "${COURSE_HTTP_PORT:-}" && -f .env ]]; then
  COURSE_HTTP_PORT="$(sed -n 's/^COURSE_HTTP_PORT=//p' .env | tail -n1)"
fi
export COURSE_HTTP_PORT="${COURSE_HTTP_PORT:-8080}"

[[ -d "$STATE_DIR" ]] || die "no deployment state at $STATE_DIR"
[[ ! -e "$STATE_DIR/pending-operation" ]] \
  || die "pending operation found: $(cat "$STATE_DIR/pending-operation")"
current="$(cat "$STATE_DIR/current-image" 2>/dev/null || true)"
previous="$(cat "$STATE_DIR/previous-image" 2>/dev/null || true)"
[[ "$current" =~ $DIGEST_RE ]] || die "current-image missing or not a digest: '$current'"
[[ "$previous" =~ $DIGEST_RE ]] || die "previous-image missing or not a digest: '$previous'"
[[ "$current" != "$previous" ]] || die "current and previous are identical; nothing to roll back to"

write_state pending-operation "rollback from=$current to=$previous started=$(date -u +%FT%TZ) pid=$$"
log "ROLLBACK start from=$current to=$previous"

docker pull --quiet "$previous" >/dev/null || die "cannot pull previous release $previous (registry login?)"
prev_sha="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$previous")"
[[ "$prev_sha" =~ ^[a-f0-9]{40}$ ]] || die "previous release lacks a full OCI revision"

DELIVERY_API_IMAGE="$previous" docker compose -p "$PROJECT" up --detach --no-build --no-deps \
  --force-recreate --wait --wait-timeout 120 delivery-api >/dev/null 2>&1 \
  || die "previous release did not become healthy; state unchanged, pending marker kept" 3

running="$(docker inspect --format '{{.Config.Image}}' "$(docker compose -p "$PROJECT" ps -q delivery-api)")"
[[ "$running" == "$previous" ]] || die "running image $running != previous $previous; pending marker kept" 3
for _ in $(seq 1 30); do
  curl --fail --silent --max-time 3 "http://127.0.0.1:${COURSE_HTTP_PORT}/readyz" >/dev/null 2>&1 && break
  sleep 1
done
EXPECTED_GIT_SHA="$prev_sha" bash scripts/smoke.sh \
  || die "smoke failed on previous release; pending marker kept" 3
DELIVERY_API_IMAGE="$previous" EXPECTED_GIT_SHA="$prev_sha" bash scripts/regression.sh \
  || die "regression failed on previous release; pending marker kept" 3
bash scripts/verify_runtime_contract.sh | tail -n1

# Recovery passed: exchange state, then clear the marker.
write_state previous-image "$current"
write_state current-image "$previous"
rm -f -- "$STATE_DIR/pending-operation"
log "ROLLBACK success current=$previous previous=$current git_sha=$prev_sha"
printf 'PASS rollback: current=%s git_sha=%s (was %s)\n' "$previous" "$prev_sha" "$current"
