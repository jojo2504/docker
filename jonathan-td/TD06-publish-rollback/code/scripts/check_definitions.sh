#!/usr/bin/env bash
set -Eeuo pipefail
# Static policy check of the delivery definitions (used by CI and locally).
#   bash scripts/check_definitions.sh               check compose.yaml + Dockerfile
#   bash scripts/check_definitions.sh --self-test   prove that violations are rejected
# Rejects: privileged / host namespaces, Docker socket or host-root mounts, published
# API/DB ports, a non-loopback proxy port, password values in env, missing least-privilege
# controls or resource limits, unpinned images, a root or missing USER, no HEALTHCHECK.

. "$(dirname -- "${BASH_SOURCE[0]}")/course-env.sh"
cd "$APP_ROOT"

read -r -d '' POLICY <<'PY' || true
import json, re, sys
cfg = json.load(open(sys.argv[1]))
errors = []
def err(m): errors.append(m)
services = cfg.get("services", {})
for name in ("proxy", "delivery-api", "postgres"):
    if name not in services: err(f"service {name} missing")
for name, s in services.items():
    if s.get("privileged"): err(f"{name}: privileged")
    for k in ("network_mode", "pid", "ipc", "uts", "userns_mode"):
        if s.get(k) == "host": err(f"{name}: {k}=host")
    for v in s.get("volumes", []):
        src = str(v.get("source", ""))
        if "docker.sock" in src: err(f"{name}: mounts the Docker socket")
        if src == "/": err(f"{name}: mounts the host root")
    env = s.get("environment") or {}
    if "POSTGRES_PASSWORD" in env: err(f"{name}: password value in environment")
    lim = (s.get("deploy") or {}).get("resources", {}).get("limits", {})
    for k in ("memory", "cpus", "pids"):
        if not lim.get(k): err(f"{name}: no {k} limit")
    if "ALL" not in (s.get("cap_drop") or []): err(f"{name}: cap_drop ALL missing")
    if "no-new-privileges:true" not in (s.get("security_opt") or []): err(f"{name}: no-new-privileges missing")
    if not s.get("read_only"): err(f"{name}: read_only root missing")
    if s.get("user") in ("root", "0", "0:0"): err(f"{name}: runs as root")
    img = s.get("image", "")
    if name != "delivery-api" and "@sha256:" not in img: err(f"{name}: image not pinned by digest ({img})")
    ports = s.get("ports") or []
    if name == "proxy":
        if len(ports) != 1 or ports[0].get("host_ip") != "127.0.0.1":
            err(f"proxy: must publish exactly one port on 127.0.0.1 ({ports})")
    elif ports:
        err(f"{name}: publishes host ports {ports}")
nets = cfg.get("networks", {})
if not nets.get("data", {}).get("internal"): err("network data is not internal")
if "data" in (services.get("proxy", {}).get("networks") or {}): err("proxy attached to data network")

dockerfile = open(sys.argv[2]).read()
if not re.search(r"^ARG PYTHON_IMAGE=\S+@sha256:[a-f0-9]{64}\s*$", dockerfile, re.M):
    err("Dockerfile: base image not pinned by digest")
users = re.findall(r"^USER\s+(\S+)", dockerfile, re.M)
if not users or users[-1].split(":")[0] in ("root", "0"): err("Dockerfile: final USER missing or root")
if not re.search(r"^HEALTHCHECK\s", dockerfile, re.M): err("Dockerfile: HEALTHCHECK missing")
if re.search(r":latest\b", dockerfile): err("Dockerfile: uses a :latest tag")
if not re.search(r"--require-hashes", dockerfile): err("Dockerfile: dependency install is not hash-locked")

for e in errors: print("REJECT", e)
if errors: sys.exit(1)
print("PASS: definitions satisfy the delivery policy")
PY

check() { # [extra compose -f files...] ; DOCKERFILE env selects the Dockerfile
    local files=(-f compose.yaml) f out
    for f in "$@"; do files+=(-f "$f"); done
    out="$(mktemp)"
    docker compose --env-file .env.example -p "$COURSE_COMPOSE_PROJECT" "${files[@]}" \
        config --format json > "$out" || { rm -f -- "$out"; echo "REJECT compose config invalid"; return 1; }
    python3 -I -c "$POLICY" "$out" "${DOCKERFILE:-Dockerfile}" || { rm -f -- "$out"; return 1; }
    rm -f -- "$out"
}

if [[ "${1:-}" != --self-test ]]; then
    check
    exit
fi

# Self-test: each deliberate violation must be rejected.
tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
declare -A cases=(
  [db-port]=$'services:\n  postgres:\n    ports: ["5432:5432"]\n'
  [privileged]=$'services:\n  delivery-api:\n    privileged: true\n'
  [docker-sock]=$'services:\n  proxy:\n    volumes: ["/var/run/docker.sock:/var/run/docker.sock"]\n'
  [public-proxy]=$'services:\n  proxy:\n    ports: !override ["0.0.0.0:8080:8080"]\n'
  [writable-root]=$'services:\n  delivery-api:\n    read_only: false\n'
  [password-env]=$'services:\n  delivery-api:\n    environment:\n      POSTGRES_PASSWORD: example\n'
)
status=0
for name in "${!cases[@]}"; do
    printf '%s' "${cases[$name]}" > "$tmp/$name.yaml"
    if check "$tmp/$name.yaml" > "$tmp/out" 2>&1; then
        echo "SELF-TEST FAIL: violation '$name' was accepted"; status=1
    else
        echo "self-test ok: '$name' rejected ($(grep -m1 REJECT "$tmp/out"))"
    fi
done
sed 's/^USER 10001:10001$/USER root/' Dockerfile > "$tmp/Dockerfile.root"
if DOCKERFILE="$tmp/Dockerfile.root" check > "$tmp/out" 2>&1; then
    echo "SELF-TEST FAIL: root Dockerfile accepted"; status=1
else
    echo "self-test ok: 'root-user' rejected ($(grep -m1 REJECT "$tmp/out"))"
fi
check >/dev/null && echo "self-test ok: unmodified definitions pass" || { echo "SELF-TEST FAIL: clean definitions rejected"; status=1; }
exit "$status"
