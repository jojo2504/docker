#!/usr/bin/env bash
# Deploy one immutable API release by registry digest. Never builds.
#
#   bash scripts/deploy.sh ghcr.io/OWNER/REPO/delivery-api@sha256:<64 hex>
#   bash scripts/deploy.sh --initialize ghcr.io/...@sha256:<64 hex>
#
# State on the deployment host (git-ignored): deploy/state/
#   current-image      digest serving now
#   previous-image     digest to roll back to
#   pending-operation  exists only while an operation is in flight; if found
#                      at start, a previous run was interrupted -> stop.
#   history.log        append-only UTC record of every transition
#
# Contract: pull (no build) -> verify full OCI revision -> recreate only
# delivery-api -> verify running digest, /version git_sha, smoke, runtime
# contract. On candidate failure: reactivate the recorded current release and
# keep state truthful. Named volumes are never touched.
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
read_state() { [[ -f "$STATE_DIR/$1" ]] && cat "$STATE_DIR/$1" || true; }

mode=deploy
if [[ "${1:-}" == --initialize ]]; then mode=initialize; shift; fi
(($# == 1)) || die "usage: deploy.sh [--initialize] ghcr.io/...@sha256:<digest>"
target="$1"
[[ "$target" =~ $DIGEST_RE ]] \
  || die "refusing '$target': only an immutable lower-case ghcr.io/...@sha256:<64-hex> digest is accepted"

if [[ -z "${COURSE_HTTP_PORT:-}" && -f .env ]]; then
  COURSE_HTTP_PORT="$(sed -n 's/^COURSE_HTTP_PORT=//p' .env | tail -n1)"
fi
export COURSE_HTTP_PORT="${COURSE_HTTP_PORT:-8080}"

mkdir -p -- "$STATE_DIR"
[[ ! -e "$STATE_DIR/pending-operation" ]] \
  || die "pending operation found: $(cat "$STATE_DIR/pending-operation"). Inspect and resolve before retrying."

api_id() { docker compose -p "$PROJECT" ps -q delivery-api; }

pull_and_identify() {  # prints full OCI revision of $1
  docker pull --quiet "$1" >/dev/null || die "pull failed for $1 (registry access?)"
  local rev
  rev="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$1")"
  [[ "$rev" =~ ^[a-f0-9]{40}$ ]] || die "image $1 lacks a full 40-char OCI revision label (got '$rev')"
  printf '%s' "$rev"
}

activate() {  # $1 image -> recreate only delivery-api with it
  DELIVERY_API_IMAGE="$1" docker compose -p "$PROJECT" up --detach --no-build --no-deps \
    --force-recreate --wait --wait-timeout 120 delivery-api >/dev/null 2>&1
}

verify() {  # $1 image $2 expected sha -> 0 if all checks pass
  local image="$1" sha="$2" running
  running="$(docker inspect --format '{{.Config.Image}}' "$(api_id)")" || return 1
  [[ "$running" == "$image" ]] || { echo "verify: running $running != $image"; return 1; }
  for _ in $(seq 1 30); do
    curl --fail --silent --max-time 3 "http://127.0.0.1:${COURSE_HTTP_PORT}/readyz" >/dev/null 2>&1 && break
    sleep 1
  done
  EXPECTED_GIT_SHA="$sha" bash scripts/smoke.sh || return 1
  bash scripts/verify_runtime_contract.sh >/dev/null || { echo "verify: runtime contract failed"; return 1; }
}

if [[ "$mode" == initialize ]]; then
  [[ -z "$(read_state current-image)" ]] || die "state already initialized (current=$(read_state current-image))"
  sha="$(pull_and_identify "$target")"
  running="$(docker inspect --format '{{.Config.Image}}' "$(api_id)" 2>/dev/null || true)"
  [[ "$running" == "$target" ]] || die "--initialize must name the release already running (running=$running)"
  verify "$target" "$sha" || die "running release fails verification; not recording it as known-good"
  write_state current-image "$target"
  log "INITIALIZE current=$target git_sha=$sha"
  printf 'PASS initialize: current-image=%s\n' "$target"
  exit 0
fi

current="$(read_state current-image)"
[[ -n "$current" ]] || die "no current-image recorded; run --initialize with the known-good digest first"
[[ "$current" =~ $DIGEST_RE ]] || die "recorded current-image is not a digest: $current"
[[ "$target" != "$current" ]] || die "candidate is already current: $target"

write_state pending-operation "deploy candidate=$target from=$current started=$(date -u +%FT%TZ) pid=$$"
log "DEPLOY start candidate=$target current=$current"

candidate_sha="$(pull_and_identify "$target")"
log "candidate pulled git_sha=$candidate_sha (no build)"

if activate "$target" && verify "$target" "$candidate_sha"; then
  write_state previous-image "$current"
  write_state current-image "$target"
  rm -f -- "$STATE_DIR/pending-operation"
  log "DEPLOY success current=$target previous=$current"
  printf 'PASS deploy: current=%s git_sha=%s previous=%s\n' "$target" "$candidate_sha" "$current"
  exit 0
fi

log "DEPLOY candidate FAILED verification; recovering to $current"
current_sha="$(pull_and_identify "$current")"
if activate "$current" && verify "$current" "$current_sha"; then
  rm -f -- "$STATE_DIR/pending-operation"
  log "RECOVERED current=$current (candidate $target rejected)"
  die "candidate $target failed; recovered to $current" 1
fi
write_state pending-operation "FAILED deploy candidate=$target; recovery to $current ALSO failed at $(date -u +%FT%TZ)"
log "RECOVERY FAILED; manual intervention required"
die "candidate failed and automatic recovery failed; see $STATE_DIR/history.log" 3
