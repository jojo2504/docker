#!/usr/bin/env bash
set -Eeuo pipefail
# Deploy exactly one immutable API image: ghcr.io/<owner>/<repo>/<name>@sha256:<64 hex>.
#
#   bash scripts/deploy.sh <digest-ref>               deploy a candidate D over current P
#   bash scripts/deploy.sh --initialize <digest-ref>  one-time: record the running image as P
#
# Contract
#  - rejects tags / anything that is not a GHCR sha256 digest, before touching anything;
#  - pulls (never builds) and reads the full OCI Git revision from the image;
#  - recreates ONLY delivery-api; postgres, proxy and the data/secret volumes stay;
#  - verifies the running .Config.Image, /version.git_sha and the runtime contract;
#  - success: previous-image := P, current-image := D;
#  - failure: recreates P and verifies it; state still names P as current;
#  - deploy/state/pending-operation exists while an operation runs. If the script is
#    interrupted it stays behind and blocks the next deploy/rollback until reviewed.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

project="$COURSE_COMPOSE_PROJECT"
state=deploy/state
digest_re='^ghcr\.io/[a-z0-9._-]+(/[a-z0-9._-]+)+@sha256:[a-f0-9]{64}$'

die() { printf 'ERROR: %s\n' "$1" >&2; exit "${2:-1}"; }
log() { printf '[%s] %s\n' "$(date -u +%FT%TZ)" "$*"; }
write_state() { printf '%s\n' "$2" > "$state/.$1.tmp"; mv -f -- "$state/.$1.tmp" "$state/$1"; }
running_image() { docker inspect --format '{{.Config.Image}}' "$(docker compose -p "$project" ps -q delivery-api)"; }
revision_of() { docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$1"; }

activate() { # image -> recreate only the API with that image and wait for health
    DELIVERY_API_IMAGE="$1" docker compose -p "$project" up --detach --no-build --no-deps \
        --force-recreate --wait --wait-timeout 120 delivery-api
}
verify() { # image revision -> identity, behaviour and runtime contract
    [[ "$(running_image)" == "$1" ]] || { echo "running image $(running_image) != $1" >&2; return 1; }
    EXPECTED_GIT_SHA="$2" bash scripts/smoke.sh
    bash scripts/verify_runtime_contract.sh
}

initialize=false
if [[ "${1:-}" == --initialize ]]; then initialize=true; shift; fi
(($# == 1)) || die "usage: deploy.sh [--initialize] ghcr.io/<owner>/<repo>/<image>@sha256:<digest>" 2
target="$1"
[[ "$target" =~ $digest_re ]] || die "refusing '$target': only an immutable ghcr.io/...@sha256:<64 hex> reference is accepted" 2

mkdir -p "$state"
[[ ! -e "$state/pending-operation" ]] || die "pending operation found; review it first: $(cat "$state/pending-operation")" 3

if $initialize; then
    [[ ! -e "$state/current-image" ]] || die "state already initialised (current-image exists)"
    [[ "$(running_image)" == "$target" ]] || die "running API is $(running_image), not $target"
    rev="$(revision_of "$target")"; [[ "$rev" =~ ^[a-f0-9]{40}$ ]] || die "image lacks a full OCI revision"
    verify "$target" "$rev"
    write_state current-image "$target"
    log "initialised: current-image=$target (revision $rev)"
    exit 0
fi

[[ -s "$state/current-image" ]] || die "no recorded current image; run --initialize with the known-good digest first"
previous="$(cat "$state/current-image")"
[[ "$previous" =~ $digest_re ]] || die "recorded current image is not a digest: $previous"
[[ "$target" != "$previous" ]] || die "$target is already the current release"
[[ "$(running_image)" == "$previous" ]] || die "running API $(running_image) differs from recorded current $previous; reconcile first"

write_state pending-operation "deploy from=$previous to=$target started=$(date -u +%FT%TZ) pid=$$"
log "pending: deploy $previous -> $target"

recover() {
    log "candidate failed; recovering to $previous"
    local prev_rev; prev_rev="$(revision_of "$previous")"
    if activate "$previous" && verify "$previous" "$prev_rev"; then
        write_state last-failure "candidate=$target failed_at=$(date -u +%FT%TZ) recovered_to=$previous"
        rm -f -- "$state/pending-operation"
        log "recovered: $previous is running and verified; current-image unchanged"
        exit 1
    fi
    log "RECOVERY FAILED: pending-operation kept for manual review"
    exit 4
}

docker pull "$target" || recover
rev="$(revision_of "$target")"
[[ "$rev" =~ ^[a-f0-9]{40}$ ]] || { echo "candidate lacks a full OCI revision label" >&2; recover; }
log "candidate revision $rev"
activate "$target" || recover
verify "$target" "$rev" || recover

write_state previous-image "$previous"
write_state current-image "$target"
rm -f -- "$state/pending-operation"
log "deployed: current-image=$target previous-image=$previous revision=$rev"
