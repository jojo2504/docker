#!/usr/bin/env bash
set -Eeuo pipefail
# Roll the API back to the recorded previous digest P (state written by deploy.sh).
#
#   bash scripts/rollback.sh
#
# Contract
#  - requires deploy/state/current-image (D) and previous-image (P), both GHCR digests;
#  - pulls P if needed, recreates ONLY delivery-api with P (a restart of D is not rollback);
#  - verifies .Config.Image == P, /version.git_sha == P's OCI revision, the runtime
#    contract and the full regression suite;
#  - only after all checks pass, exchanges state: current := P, previous := D;
#  - never touches the database volume: an image rollback does not roll data back.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

project="$COURSE_COMPOSE_PROJECT"
state=deploy/state
digest_re='^ghcr\.io/[a-z0-9._-]+(/[a-z0-9._-]+)+@sha256:[a-f0-9]{64}$'

die() { printf 'ERROR: %s\n' "$1" >&2; exit "${2:-1}"; }
log() { printf '[%s] %s\n' "$(date -u +%FT%TZ)" "$*"; }
write_state() { printf '%s\n' "$2" > "$state/.$1.tmp"; mv -f -- "$state/.$1.tmp" "$state/$1"; }

(($# == 0)) || die "usage: rollback.sh (targets are read from $state)" 2
[[ ! -e "$state/pending-operation" ]] || die "pending operation found; review it first: $(cat "$state/pending-operation")" 3
[[ -s "$state/current-image" && -s "$state/previous-image" ]] || die "current-image and previous-image must both be recorded"
current="$(cat "$state/current-image")"
previous="$(cat "$state/previous-image")"
[[ "$current" =~ $digest_re && "$previous" =~ $digest_re ]] || die "recorded images must be GHCR digests"
[[ "$current" != "$previous" ]] || die "current and previous are the same image; nothing to roll back to"

write_state pending-operation "rollback from=$current to=$previous started=$(date -u +%FT%TZ) pid=$$"
log "pending: rollback $current -> $previous"

docker image inspect "$previous" >/dev/null 2>&1 || docker pull "$previous"
rev="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$previous")"
[[ "$rev" =~ ^[a-f0-9]{40}$ ]] || die "previous image lacks a full OCI revision; pending-operation kept" 4

DELIVERY_API_IMAGE="$previous" docker compose -p "$project" up --detach --no-build --no-deps \
    --force-recreate --wait --wait-timeout 120 delivery-api \
    || die "previous image did not become healthy; pending-operation kept" 4
active="$(docker inspect --format '{{.Config.Image}}' "$(docker compose -p "$project" ps -q delivery-api)")"
[[ "$active" == "$previous" ]] || die "active image $active != $previous; pending-operation kept" 4
EXPECTED_GIT_SHA="$rev" bash scripts/smoke.sh || die "smoke failed on $previous; pending-operation kept" 4
bash scripts/verify_runtime_contract.sh || die "runtime contract failed on $previous; pending-operation kept" 4
DELIVERY_API_IMAGE="$previous" EXPECTED_GIT_SHA="$rev" bash scripts/regression.sh \
    || die "regression failed on $previous; pending-operation kept" 4

# Recovery verified: exchange the records.
write_state previous-image "$current"
write_state current-image "$previous"
rm -f -- "$state/pending-operation"
log "rolled back: current-image=$previous (revision $rev) previous-image=$current"
