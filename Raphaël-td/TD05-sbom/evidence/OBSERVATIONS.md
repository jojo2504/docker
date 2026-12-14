# TD5 — Observations

- UTC: 2026-12-02T17:03Z–17:11Z. Docker Engine 28.5.1 (Docker Desktop 4.49.0, WSL2). Trivy 0.73.0.
- Scanned = running digest: `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded` (scanned-digest.txt; checkpoint asserts equality).
- Hardened definition commit: `49f1e227d5c7ee3fd99c627576830af0964568d7` (`compose.yaml`, `scripts/bootstrap.sh`, `scripts/verify_runtime_contract.sh`). The image itself is unchanged; all controls are runtime controls, so the scan still describes the running digest.

## Baseline
before-smoke PASS, before-regression PASS (item 5), running image == release digest.

## SBOM / scan (Step 2)
- Image exported with `docker image save` into a temp dir and mounted **read-only** into Trivy. **No docker.sock mount.**
- Scanner DB: "Need to update DB", downloaded `mirror.gcr.io/aquasec/trivy-db:2` (140.81 MiB) at 17:04:44Z–17:05:23Z. Fresh at scan time, no offline failure.
- `sbom.cdx.json`: CycloneDX, 102 components. `vulnerabilities.json`: CRITICAL 0 / HIGH 61 / MEDIUM 151 / LOW 97 / UNKNOWN 12 (unfiltered).
- scanner-artifacts.sha256: sbom `sha256sum` and vulnerabilities `sha256sum` recorded; `sha256sum -c` OK (checkpoint.txt).

## Hardening (Step 3)
| Service | User | Root FS | Writable | Caps | Privilege gain | Limits |
|---|---|---|---|---|---|---|
| delivery-api | 10001:10001 (+20001) | read-only | `/tmp` tmpfs | ALL dropped | no-new-privileges | 256m / 0.5 CPU / 100 pids |
| proxy | 101:101 | read-only | `/tmp` tmpfs (pid + temp paths) | ALL dropped | no-new-privileges | 64m / 0.25 / 64 |
| postgres | 70:70 | read-only | data volume (documented exception), `/var/run/postgresql` + `/tmp` tmpfs | ALL dropped | no-new-privileges | 512m / 1 / 200 |

After `up --force-recreate --wait`: smoke PASS, regression PASS (item 6), `verify_runtime_contract.sh` **PASS** (contract-hardened.txt). The same verifier against the pre-hardening stack **failed 11 checks** (contract-before-hardening.txt), so it rejects a violated requirement.

## Allowed vs denied (Step 4)
- API: `uid=10001 groups=10001,20001`, `CapEff: 0000000000000000`, `NoNewPrivs: 1`, secret readable (api-identity.txt).
- Proxy: `uid=101`, CapEff 0, NoNewPrivs 1 (proxy-identity.txt).
- Postgres: all processes UID 70 (postgres-process.txt), CapEff 0, data dir writable, `/etc` write → `Read-only file system` (postgres-identity.txt).
- **Denied:** `docker exec --user 0 <api> touch /app/td05-denied` → `touch: cannot touch '/app/td05-denied': Read-only file system`, **exit_code=1** (root-write-denied.txt). The denial comes from the read-only mount, not from file ownership: even root is refused, and `ReadonlyRootfs=true`. `chown /app` → `Read-only file system` too.
- **Allowed:** `/tmp` write in API works (tmp-write-allowed.txt); smoke passes right after the denial (allowed-after-denial.txt).
- Password leak scan of `evidence/`: PASS (evidence-leak-check.txt).

## Triage decision (TRIAGE.md)
Example: Werkzeug 3.1.8 CVE-2026-102598 (MEDIUM, fix 3.1.9) is reachable on the request path → **rebuild** with a regenerated hash lock, rescan the new digest, retest, promote via TD6. Owner Raphael, review/expiry **2026-12-16**. Interim mitigation is the 16 KiB body limit plus proxy timeouts. OS HIGHs without a fix (util-linux family) get a time-bounded accept until 2027-01-15, mitigated by cap_drop/no-new-privileges/read-only root.

## Recovery / definition replay (Step 5, known-good-replay.txt)
- Known-good TD4 definition `c4fad30` started from a detached `git worktree` (API `ReadonlyRootfs=false`): known-good-smoke PASS.
- Returned to hardened `49f1e22` (`ReadonlyRootfs=true`): returned-hardened-smoke PASS, returned-hardened-regression PASS (item 7), worktree removed, volumes untouched.
- Difference between definitions: `compose.yaml` +29 lines (definition-diff.patch): user, read_only, tmpfs, cap_drop, security_opt per service. nginx.conf unchanged. This proves definition replay, not image rollback (TD6).

## Live checkpoint (checkpoint.txt)
PASS: running == scanned digest, smoke, regression (item 8), runtime contract, read-only + ALL caps, UID 10001, secret readable, forbidden write refused, checksums and SBOM/JSON assertions.

## Remaining limitation
Docker Desktop's daemon is rootful. Any member of the WSL `docker` group, or anyone who gets a socket, has root-equivalent control of all containers, including unrelated stacks on the same daemon. The 61 HIGH OS findings remain until the base image is refreshed and rebuilt.
