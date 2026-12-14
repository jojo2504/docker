#!/usr/bin/env bash
# Inspect the RUNNING docker-delivery stack against the course runtime
# contract. Prints one line per check and exits 1 if any check fails.
#
# Contract: proxy is the only published service, on 127.0.0.1; API/database
# private; secret delivered as a read-only file (no value in env); bounded
# memory/CPU/PIDs; API and proxy non-root, read-only root, ALL caps dropped,
# no-new-privileges; no privileged mode, host namespaces or docker.sock.
set -Eeuo pipefail

PROJECT=docker-delivery
failures=0
check() {  # check "description" command...
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then printf 'ok   %s\n' "$desc"
  else printf 'FAIL %s\n' "$desc"; failures=$((failures + 1)); fi
}
insp() { docker inspect --format "$2" "$1"; }
cid() { docker compose -p "$PROJECT" ps -q "$1"; }
eq() { [[ "$1" == "$2" ]]; }
ne() { [[ "$1" != "$2" ]]; }
nonzero() { [[ -n "$1" && "$1" != 0 ]]; }

api="$(cid delivery-api)"; proxy="$(cid proxy)"; pg="$(cid postgres)"
for pair in "delivery-api:$api" "proxy:$proxy" "postgres:$pg"; do
  [[ -n "${pair#*:}" ]] || { echo "FAIL ${pair%%:*} is not running"; exit 1; }
done

# Exposure
check "postgres has no host port binding"      eq "$(insp "$pg" '{{json .HostConfig.PortBindings}}')" '{}'
check "delivery-api has no host port binding"  eq "$(insp "$api" '{{json .HostConfig.PortBindings}}')" '{}'
check "proxy publishes only on 127.0.0.1"      eq "$(insp "$proxy" '{{range $p,$b := .HostConfig.PortBindings}}{{range $b}}{{.HostIp}};{{end}}{{end}}')" '127.0.0.1;'
check "postgres only on the internal data network" eq "$(insp "$pg" '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}')" "${PROJECT}_data "
check "data network is internal"               eq "$(docker network inspect -f '{{.Internal}}' "${PROJECT}_data")" true

# Secret delivery
for svc in api pg; do
  id="${!svc}"
  check "$svc: POSTGRES_PASSWORD_FILE set"     bash -c "docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' $id | grep -qx 'POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password.txt'"
  check "$svc: no POSTGRES_PASSWORD value in env" bash -c "! docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' $id | grep -q '^POSTGRES_PASSWORD='"
  check "$svc: secret mount is read-only"       eq "$(insp "$id" '{{range .Mounts}}{{if eq .Destination "/run/secrets"}}{{.RW}}{{end}}{{end}}')" false
done
check "api can read the secret file"           docker exec "$api" test -r /run/secrets/postgres_password.txt
check "postgres data on named volume docker-delivery_pgdata" eq "$(insp "$pg" '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Type}}:{{.Name}}{{end}}{{end}}')" volume:docker-delivery_pgdata

# Bounded resources + generic safety on every service
for svc in api proxy pg; do
  id="${!svc}"
  check "$svc: memory limit set"   nonzero "$(insp "$id" '{{.HostConfig.Memory}}')"
  check "$svc: cpu limit set"      nonzero "$(insp "$id" '{{.HostConfig.NanoCpus}}')"
  check "$svc: pids limit set"     nonzero "$(insp "$id" '{{if .HostConfig.PidsLimit}}{{.HostConfig.PidsLimit}}{{end}}')"
  check "$svc: not privileged"     eq "$(insp "$id" '{{.HostConfig.Privileged}}')" false
  check "$svc: no host pid/net/ipc namespace" bash -c "! docker inspect -f '{{.HostConfig.PidMode}} {{.HostConfig.NetworkMode}} {{.HostConfig.IpcMode}}' $id | grep -qw host"
  check "$svc: no docker.sock mount" bash -c "! docker inspect -f '{{range .Mounts}}{{println .Source}}{{end}}' $id | grep -q docker.sock"
  check "$svc: read-only root filesystem" eq "$(insp "$id" '{{.HostConfig.ReadonlyRootfs}}')" true
  check "$svc: cap_drop ALL"       bash -c "docker inspect -f '{{json .HostConfig.CapDrop}}' $id | grep -q ALL"
  check "$svc: no added capabilities" eq "$(insp "$id" '{{json .HostConfig.CapAdd}}')" null
  check "$svc: no-new-privileges"  bash -c "docker inspect -f '{{json .HostConfig.SecurityOpt}}' $id | grep -q no-new-privileges"
done

# Identities of the running processes
check "api process UID is 10001"      eq "$(docker exec "$api" id -u)" 10001
check "proxy process UID is non-zero" ne "$(docker exec "$proxy" id -u)" 0
check "postgres process UID is 70"    eq "$(docker exec "$pg" id -u)" 70
check "api PID 1 NoNewPrivs=1 CapEff=0" bash -c "docker exec $api grep -E '^(CapEff|NoNewPrivs):' /proc/1/status | tr -s ' \t' ' ' | tr '\n' ';' | grep -qx 'CapEff: 0000000000000000;NoNewPrivs: 1;'"

if ((failures)); then
  printf 'FAIL runtime contract: %d check(s) failed\n' "$failures"; exit 1
fi
printf 'PASS runtime contract: all checks passed\n'
