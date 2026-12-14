#!/usr/bin/env bash
set -Eeuo pipefail
# Prepare only the labelled course resources used by TD03 onward and provision
# the PostgreSQL password as a file inside a Docker-owned volume.
#  - refuses to reuse a same-named object that does not carry our labels;
#  - never prints the password; the host copy lives in ignored secrets/ (0600);
#  - the in-volume file is owned 70:20001 mode 0440: readable by the postgres
#    user (UID 70 in postgres:alpine) and by group 20001, which the API joins;
#    the directory is root:20001 0751 so UID 70 can traverse but not list it.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

LAB_LABEL="${LAB_LABEL:-TD03}"
NETWORK="${TD03_NETWORK:-td03-private}"
DATA_VOLUME="docker-delivery_pgdata"
SECRET_VOLUME="docker-delivery_course-secret"
SECRET_HOST_FILE="secrets/postgres_password.txt"
SECRET_GID=20001
POSTGRES_UID=70

die() { printf 'STOP: %s\n' "$*" >&2; exit 1; }

# Accept an existing object only if it carries our environment label.
check_owned() { # kind name
    local labels
    labels="$(docker "$1" inspect --format '{{json .Labels}}' "$2")"
    case "$labels" in
        *'"course.environment":"course-lab"'*) printf 'reuse %s %s %s\n' "$1" "$2" "$labels" ;;
        *) die "$1 $2 exists without course labels ($labels); inspect it before reuse" ;;
    esac
}

ensure() { # kind name [extra create args...]
    local kind="$1" name="$2"; shift 2
    if docker "$kind" inspect "$name" >/dev/null 2>&1; then
        check_owned "$kind" "$name"
    else
        docker "$kind" create --label "course.lab=$LAB_LABEL" \
            --label course.environment=course-lab "$@" "$name" >/dev/null
        printf 'created %s %s\n' "$kind" "$name"
    fi
}

ensure network "$NETWORK" --driver bridge
ensure volume "$DATA_VOLUME"
ensure volume "$SECRET_VOLUME"

# Host copy of the password: generated once, never displayed, never committed.
umask 077
mkdir -p secrets
if [[ ! -s "$SECRET_HOST_FILE" ]]; then
    # 32 random bytes, base64url without padding: no shell/URL-special characters.
    head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n' > "$SECRET_HOST_FILE"
    printf 'generated %s (mode %s, value not shown)\n' "$SECRET_HOST_FILE" "$(stat -c %a "$SECRET_HOST_FILE")"
fi
git check-ignore -q "$SECRET_HOST_FILE" || die "$SECRET_HOST_FILE is not ignored by Git"

# Copy into the Docker-owned volume through a short-lived, network-less helper.
docker run --rm --network none --platform "$COURSE_IMAGE_PLATFORM" \
    --label "course.lab=$LAB_LABEL" --label course.environment=course-lab \
    --mount "type=bind,source=$APP_ROOT/secrets,target=/in,readonly" \
    --mount "type=volume,source=$SECRET_VOLUME,target=/run/secrets" \
    --entrypoint sh "$POSTGRES_IMAGE" -c "
        install -m 0440 -o $POSTGRES_UID -g $SECRET_GID /in/postgres_password.txt /run/secrets/postgres_password.txt
        chown root:$SECRET_GID /run/secrets && chmod 0751 /run/secrets
        stat -c 'in-volume %n owner=%u:%g mode=%a size=%s' /run/secrets /run/secrets/postgres_password.txt"
