# TD05 observations

- Time: 2026-12-02, 17:13Z–17:19Z (UTC times in each file). Docker Engine 29.9.0, rootful,
  cgroup v2, seccomp builtin. My Laptop. I performed this work.
- Scanned and running digest (identical, checked by the checkpoint):
  `ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`.

## Supply chain

- Trivy `aquasec/trivy:0.73.0@sha256:4bbf3824…` read an exported tar
  (`docker image save`) mounted read-only; the Docker socket was never mounted.
- Database status (`scan-stderr.txt`): "Need to update DB" -> downloaded
  `mirror.gcr.io/aquasec/trivy-db:2` at 17:14:50Z; report CreatedAt 17:15:33Z. No offline/update failure.
- SBOM: CycloneDX 1.7, 102 components. Scan: Debian 13.7 (87 OS packages) + Python venv.
- Hashes (`scanner-artifacts.sha256`, `sha256sum -c` OK):
  - `ebbc8f140c71f0d03e7f54764f5b7f47ccbcb8b3012ec00c830e8683d9bb4ae6  evidence/TD05/sbom.cdx.json`
  - `1a226063be0942b5ae489cffffb8ff06cfd1a3df04b3a0158007dbe1a956cdbd  evidence/TD05/vulnerabilities.json`
- Findings observed: 0 CRITICAL, 61 HIGH (18 distinct CVEs, all Debian base packages),
  151 MEDIUM, 97 LOW, 12 UNKNOWN; Python packages: 11 MEDIUM, 3 LOW.
- One triage decision (`TRIAGE.md`): CVE-2026-85091 zlib1g — fix exists, function not on our
  request path, base frozen by the course manifest -> time-bounded accept, owner jojo2504,
  **expires 2026-12-16**; rebuild + new scan + tests when an approved base ships the fix.

## Controls (compose.yaml, nginx/nginx.conf — `known-good-vs-hardened.diff`)

| | API | proxy | postgres |
|---|---|---|---|
| user | 10001:10001 | 101 | 70:70 (was root entrypoint + su-exec) |
| read-only root | yes, tmpfs /tmp (16m, noexec) | yes, tmpfs /tmp (16m, noexec) | yes, tmpfs /var/run/postgresql + /tmp; data volume writable (documented exception) |
| cap_drop | ALL | ALL | ALL |
| no-new-privileges | yes | yes | yes |
| limits | 0.5 CPU / 256M / 100 pids | 0.5 / 128M / 100 | 1.0 / 512M / 200 |

Nginx temp paths moved to /tmp. The image was not rebuilt (same digest, so the scan still applies).

## Allowed vs denied

- Allowed: `smoke-hardened.txt` PASS, `regression-hardened.txt` PASS, `runtime-contract.txt` PASS,
  `allowed-after-denial.txt` PASS.
- API `id`: `uid=10001(app) gid=10001(app) groups=10001(app),20001`, `CapEff: 0000000000000000`,
  `NoNewPrivs: 1`, password file readable (`api-identity.txt`). Proxy: uid 101, CapEff 0, NoNewPrivs 1.
- postgres: every process UID 70, CapEff 0, NoNewPrivs 1; writing to the data volume works, `touch /etc/td05`
  -> `Read-only file system` (`postgres-process.txt`).
- Denied: `docker exec --user 0 <api> touch /app/td05-denied` -> `touch: cannot touch '/app/td05-denied': Read-only file system`,
  **exit_code=1** (`root-write-denied.txt`). Even root fails, and the message names the read-only
  filesystem, so the denial comes from `ReadonlyRootfs=true`, not from file ownership.
- Verifier negative test (`verifier-negative-test.txt`): proxy recreated with `read_only: false` ->
  `FAIL proxy root filesystem is writable`, exit_code=1; restored -> PASS.
- Evidence leak scan: `PASS: the current password value was not found in local evidence files`.

## Recovery (definition replay)

- Replayed TD04 known-good `50093cb0…` from a temporary git worktree: config ok, all healthy,
  controls visibly absent (readonly=false, capdrop=null), smoke PASS (`known-good-*.txt`).
- Returned to the hardened definition: healthy, smoke PASS, regression PASS (`returned-hardened-*.txt`).
  Data and secret volumes untouched. This is a definition replay, not an image rollback (TD06).

## Remaining limitation

Rootful Docker: my user is in group `docker`, which is root-equivalent on this laptop; no container
control fixes that. Also 61 HIGH OS findings remain accepted until 2026-12-16, relying on the
controls above. A new base or rebuild gives a new digest and needs a new scan and approval.
