#!/usr/bin/env bash
set -Eeuo pipefail
# Inspect the running stack and reject any violated runtime requirement:
#  - only the proxy publishes, only on 127.0.0.1; API and DB publish nothing
#  - DB only on the internal data network; proxy not on the data network
#  - API runs a GHCR digest; password only as a *_FILE path, mounted read-only
#  - no privileged/host-namespace container, no docker.sock mount
#  - memory, CPU and pids limits set on every service
#  - API and proxy: non-root, read-only root, CapDrop ALL, no-new-privileges
#  - postgres: non-root steady state, CapDrop ALL, no-new-privileges

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
project="$COURSE_COMPOSE_PROJECT"
failures=0
bad() { printf 'FAIL %s\n' "$*" >&2; failures=$((failures + 1)); }
ok()  { printf 'ok   %s\n' "$*"; }
cid() { docker compose -p "$project" ps -q "$1"; }
fmt() { docker inspect --format "$1" "$2"; }

for svc in proxy delivery-api postgres; do
    c="$(cid "$svc")"; [[ -n "$c" ]] || { bad "$svc not running"; continue; }

    [[ "$(fmt '{{.HostConfig.Privileged}}' "$c")" == false ]] || bad "$svc is privileged"
    for ns in NetworkMode PidMode IpcMode UTSMode UsernsMode; do
        [[ "$(fmt "{{.HostConfig.$ns}}" "$c")" != host ]] || bad "$svc uses host $ns"
    done
    if fmt '{{range .Mounts}}{{.Source}} {{end}}' "$c" | grep -q 'docker.sock'; then bad "$svc mounts the Docker socket"; fi
    if fmt '{{range .Mounts}}{{.Source}}|{{.Destination}} {{end}}' "$c" | grep -qE '(^| )/\|'; then bad "$svc mounts the host root"; fi
    [[ "$(fmt '{{.HostConfig.Memory}}' "$c")" -gt 0 ]] || bad "$svc has no memory limit"
    [[ "$(fmt '{{.HostConfig.NanoCpus}}' "$c")" -gt 0 ]] || bad "$svc has no CPU limit"
    [[ "$(fmt '{{if .HostConfig.PidsLimit}}{{.HostConfig.PidsLimit}}{{else}}0{{end}}' "$c")" -gt 0 ]] || bad "$svc has no pids limit"
    fmt '{{json .HostConfig.CapDrop}}' "$c" | grep -q '"ALL"' || bad "$svc does not drop ALL capabilities"
    fmt '{{json .HostConfig.SecurityOpt}}' "$c" | grep -q 'no-new-privileges:true' || bad "$svc lacks no-new-privileges"
    user="$(fmt '{{.Config.User}}' "$c")"
    [[ -n "$user" && "$user" != root && "${user%%:*}" != 0 ]] || bad "$svc configured user is root/empty ($user)"
    ports="$(fmt '{{json .HostConfig.PortBindings}}' "$c")"
    if [[ "$svc" == proxy ]]; then
        [[ "$ports" == '{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"'"${COURSE_HTTP_PORT:-8080}"'"}]}' ]] || bad "proxy publication not loopback-only: $ports"
    else
        [[ "$ports" == '{}' || "$ports" == null ]] || bad "$svc publishes host ports: $ports"
    fi
    if [[ "$svc" != postgres ]]; then
        [[ "$(fmt '{{.HostConfig.ReadonlyRootfs}}' "$c")" == true ]] || bad "$svc root filesystem is writable"
    fi
    if fmt '{{range .Config.Env}}{{println .}}{{end}}' "$c" | grep -qE '^POSTGRES_PASSWORD='; then bad "$svc has a password value in its environment"; fi
    ok "$svc checked"
done

api="$(cid delivery-api)"; pg="$(cid postgres)"; px="$(cid proxy)"
case "$(fmt '{{.Config.Image}}' "$api")" in ghcr.io/*@sha256:*) ok "API runs a registry digest";; *) bad "API image is not a GHCR digest";; esac
[[ "$(docker exec "$api" id -u)" == 10001 ]] && ok "API process UID 10001" || bad "API process is not UID 10001"
docker exec "$api" test -r /run/secrets/postgres_password.txt && ok "API can read the password file" || bad "API cannot read the password file"
for c in "$api" "$pg"; do
    fmt '{{range .Mounts}}{{if eq .Destination "/run/secrets"}}{{.RW}}{{end}}{{end}}' "$c" | grep -qx false || bad "$(fmt '{{.Name}}' "$c") secret mount is not read-only"
done
pg_user="$(docker top "$pg" -eo pid,user,args | awk 'NR>1 && $3 ~ /postgres$/ {print $2; exit}')"
[[ -n "$pg_user" && "$pg_user" != root ]] && ok "postgres steady-state user $pg_user" || bad "postgres runs as root"
pg_nets="$(fmt '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$pg")"
[[ "$pg_nets" == "${project}_data " ]] || bad "postgres networks: $pg_nets"
[[ "$(docker network inspect --format '{{.Internal}}' "${project}_data")" == true ]] || bad "data network is not internal"
fmt '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$px" | grep -q "${project}_data" && bad "proxy is attached to the data network"
ok "network segmentation checked"

if ((failures > 0)); then echo "FAIL: $failures runtime contract violation(s)" >&2; exit 1; fi
echo "PASS: runtime contract (isolation, secrets, limits, least privilege)"
