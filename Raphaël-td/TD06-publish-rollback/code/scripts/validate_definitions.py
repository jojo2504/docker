#!/usr/bin/env python3
"""Static safety gate for the delivery definitions (no Docker execution).

Usage:
  python3 scripts/validate_definitions.py RESOLVED_COMPOSE_JSON DOCKERFILE WORKFLOW

RESOLVED_COMPOSE_JSON is the output of
  docker compose --env-file .env.example -p docker-delivery config --format json

Rejects (exit 1) any violation of the public course safety requirements:
only proxy published, on 127.0.0.1; no privileged / host namespaces /
docker.sock; digest-pinned images; non-root read-only API and proxy with all
capabilities dropped and no-new-privileges; bounded resources; secret as a
read-only file; pinned base image and numeric non-root USER in the Dockerfile;
third-party GitHub Actions pinned to full commit SHAs.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

DIGEST = re.compile(r"@sha256:[a-f0-9]{64}$")
ACTION_SHA = re.compile(r"^\s*-?\s*uses:\s*([^@\s]+)@([^\s#]+)", re.M)

errors: list[str] = []


def err(msg: str) -> None:
    errors.append(msg)


def check_compose(model: dict) -> None:
    services = model.get("services", {})
    for name in ("proxy", "delivery-api", "postgres"):
        if name not in services:
            err(f"compose: service {name} missing")
    for name, svc in services.items():
        ports = svc.get("ports") or []
        if name != "proxy" and ports:
            err(f"compose: {name} publishes host ports {ports}")
        if name == "proxy":
            if len(ports) != 1:
                err("compose: proxy must publish exactly one port")
            for p in ports:
                if p.get("host_ip") != "127.0.0.1":
                    err(f"compose: proxy port not bound to 127.0.0.1: {p}")
        if svc.get("privileged"):
            err(f"compose: {name} is privileged")
        for key in ("network_mode", "pid", "ipc"):
            if str(svc.get(key, "")) == "host":
                err(f"compose: {name} uses host {key}")
        for vol in svc.get("volumes") or []:
            src = str(vol.get("source", ""))
            if "docker.sock" in src or src in ("/", "/etc", "/var/run"):
                err(f"compose: {name} mounts forbidden host path {src}")
            if vol.get("target") == "/run/secrets" and not vol.get("read_only"):
                err(f"compose: {name} secret mount is not read-only")
        image = str(svc.get("image", ""))
        if name != "delivery-api" and not DIGEST.search(image):
            err(f"compose: {name} image not digest-pinned: {image}")
        env = svc.get("environment") or {}
        if "POSTGRES_PASSWORD" in env:
            err(f"compose: {name} sets POSTGRES_PASSWORD value in environment")
        if name in ("delivery-api", "postgres") and env.get("POSTGRES_PASSWORD_FILE") != "/run/secrets/postgres_password.txt":
            err(f"compose: {name} must read the password from /run/secrets/postgres_password.txt")
        for limit in ("mem_limit", "cpus", "pids_limit"):
            if not svc.get(limit):
                err(f"compose: {name} lacks {limit}")
        if not svc.get("read_only"):
            err(f"compose: {name} root filesystem not read-only")
        if "ALL" not in (svc.get("cap_drop") or []):
            err(f"compose: {name} does not drop ALL capabilities")
        if svc.get("cap_add"):
            err(f"compose: {name} adds capabilities {svc['cap_add']}")
        if not any("no-new-privileges" in s for s in svc.get("security_opt") or []):
            err(f"compose: {name} lacks no-new-privileges")
        user = str(svc.get("user", ""))
        if not user or user.split(":")[0] in ("0", "root"):
            err(f"compose: {name} must set a non-root user (got '{user}')")
    nets = model.get("networks", {})
    if not nets.get("data", {}).get("internal"):
        err("compose: data network must be internal")


def check_dockerfile(text: str) -> None:
    if not re.search(r"^ARG PYTHON_IMAGE=\S+@sha256:[a-f0-9]{64}\s*$", text, re.M):
        err("Dockerfile: PYTHON_IMAGE base is not digest-pinned")
    users = re.findall(r"^USER\s+(\S+)", text, re.M)
    if not users or users[-1].split(":")[0] in ("0", "root") or not users[-1].split(":")[0].isdigit():
        err(f"Dockerfile: final USER must be numeric non-root (got {users[-1] if users else None})")
    if "--require-hashes" not in text:
        err("Dockerfile: dependencies not installed with --require-hashes")
    if re.search(r"^ADD\s+https?://", text, re.M):
        err("Dockerfile: remote ADD is forbidden")
    if not re.search(r"^HEALTHCHECK\s", text, re.M):
        err("Dockerfile: HEALTHCHECK missing")
    if not re.search(r'^CMD\s+\[', text, re.M):
        err("Dockerfile: CMD must be exec form")
    if "STUDENT-TASK" in text:
        err("Dockerfile: unfinished STUDENT-TASK marker")


def check_workflow(text: str) -> None:
    for action, ref in ACTION_SHA.findall(text):
        if action.startswith("./"):
            continue
        if not re.fullmatch(r"[a-f0-9]{40}", ref):
            err(f"workflow: {action}@{ref} is not pinned to a full commit SHA")
    if re.search(r"\bssh\b|appleboy/ssh|scp\s", text):
        err("workflow: CI must not SSH/deploy")


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    check_compose(json.loads(Path(argv[1]).read_text()))
    check_dockerfile(Path(argv[2]).read_text())
    check_workflow(Path(argv[3]).read_text())
    if errors:
        for e in errors:
            print(f"REJECT {e}")
        print(f"FAIL definition validation: {len(errors)} violation(s)")
        return 1
    print("PASS definition validation: compose, Dockerfile and workflow meet the safety contract")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
