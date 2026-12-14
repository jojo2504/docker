# TD05 - SBOM and hardening

Goal: same stack, **same digest**, but fewer rights for each process. Prove that a forbidden action fails for the right reason. Then do SBOM + scan + triage for that digest.

## Files

- `code/compose.yaml`: hardened version (`read_only`, `tmpfs`, `cap_drop: ALL`, `no-new-privileges`, postgres as `70:70`)
- `code/nginx/nginx.conf`: nginx temp files moved to `/tmp`
- `code/scripts/verify_runtime_contract.sh`: checks the running stack and fails if a control is missing
- `code/td04-vs-td05.diff`: changes since TD04
- `code/THREAT_MODEL.md`: asset, attacker, control and the test that could prove it doesn't work
- `code/TRIAGE.md`: decision for each HIGH CVE

## Commands

Run from the project root (with the app, the `Dockerfile` and the scripts):

```bash
set -a; . ./release.env; set +a
docker compose -p docker-delivery up -d --no-build --force-recreate --wait
bash scripts/verify_runtime_contract.sh

api=$(docker compose -p docker-delivery ps -q delivery-api)
docker exec "$api" grep -E '^(CapEff|NoNewPrivs)' /proc/1/status   # 0000000000000000 and 1
docker exec --user 0 "$api" touch /app/x   # Read-only file system
```

`--user 0` is on purpose: as 10001 we'd just get "Permission denied", which only proves file ownership. Root ignores file permissions, so here it's really `read_only` that blocks the write.

Scanning without giving Trivy the Docker socket: `docker image save` into a temp folder, then Trivy reads the tar read-only.

```bash
. scripts/course-env.sh
dir=$(mktemp -d); docker image save -o "$dir/api.tar" "$DELIVERY_API_IMAGE"; chmod -R a+rX "$dir"
docker run --rm --mount "type=bind,source=$dir,target=/scan,readonly" \
  "$TRIVY_IMAGE" image --input /scan/api.tar --format cyclonedx > sbom.cdx.json
docker run --rm --mount "type=bind,source=$dir,target=/scan,readonly" \
  "$TRIVY_IMAGE" image --input /scan/api.tar --scanners vuln --format json > vulnerabilities.json
rm -rf "$dir"
```

## Results

- Trivy 0.73.0, CycloneDX 1.7 SBOM with 102 components
- 0 CRITICAL, 61 HIGH (18 distinct CVEs, all in the base image's Debian packages), 151 MEDIUM
- triage rule: if a fix exists and it's reachable by a request, rebuild. Otherwise, a dated exception with an owner. The exceptions expire on 2026-12-16
- to check that `verify_runtime_contract.sh` can fail, I set `read_only: false` on the proxy. It returns `FAIL proxy root filesystem is writable`, then the setting is restored
- replay of the TD04 definition (with `git worktree`), then back to the hardened version: everything passes

| | API | proxy | postgres |
|---|---|---|---|
| user | 10001 | 101 | 70:70 |
| read-only | yes + tmpfs /tmp | yes + tmpfs /tmp | yes, except the data volume |
| cap_drop ALL | yes | yes | yes |
| no-new-privileges | yes | yes | yes |

## Limits

- postgres needs a writable volume
- Docker runs rootful, so being in the `docker` group is the same as being root on the machine
- a scan only means something with the digest, the scanner version and the CVE database date (all in `evidence/scanner-context.txt`)
