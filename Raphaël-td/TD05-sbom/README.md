# TD5: Least privilege and supply-chain review

**Date:** 2026-12-02 17:03–17:11 UTC · **Hardened definition:** `49f1e227d5c7ee3fd99c627576830af0964568d7` · **Scanner:** Trivy 0.73.0
**Scanned = running digest:** `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503be…2ded`

## Goal

Harden the same stack so that permitted work still succeeds and forbidden work is denied. Link the exact running digest to its SBOM, its scan and a human triage decision.

## Hardening applied (`compose.yaml`)

| Service | User | Root FS | Writable | Capabilities | Privilege gain | Limits |
|---|---|---|---|---|---|---|
| delivery-api | 10001:10001 (+group 20001) | read-only | `/tmp` tmpfs | ALL dropped | `no-new-privileges` | 256 MB / 0.5 CPU / 100 pids |
| proxy | 101:101 | read-only | `/tmp` tmpfs | ALL dropped | `no-new-privileges` | 64 MB / 0.25 / 64 |
| postgres | 70:70 | read-only | data volume (documented exception) + tmpfs | ALL dropped | `no-new-privileges` | 512 MB / 1 / 200 |

- Postgres runs directly as UID 70, so its entrypoint needs no root `chown`/`gosu`. `bootstrap.sh` now prepares the data volume as `70:70 0700`.
- **`scripts/verify_runtime_contract.sh`** checks 47 rules on the live containers: no host ports except the proxy on loopback, internal data network, secret as a read-only file, limits, not privileged, no host namespaces, no `docker.sock`, read-only root, caps dropped, real UIDs. It **passes** on the hardened stack and **failed 11 checks** on the old one, so it detects violations.

## Allowed vs denied

| Test | Result |
|---|---|
| API identity | `uid=10001 groups=10001,20001`, `CapEff 0000000000000000`, `NoNewPrivs 1`, secret readable |
| **Denied:** `docker exec --user 0 api touch /app/x` | `Read-only file system`, **exit 1**. Even root is refused |
| **Allowed:** write to `/tmp` in API | works |
| Smoke right after the denial | PASS |
| Postgres `/etc` write | `Read-only file system`; data dir writable |

## Supply chain

- Image exported with `docker image save` and scanned read-only (**no docker.sock mount**). Fresh DB downloaded 17:04:44Z.
- **SBOM:** CycloneDX, 102 components (`sbom.cdx.json`).
- **Findings (unfiltered):** CRITICAL 0 · HIGH 61 · MEDIUM 151 · LOW 97 · UNKNOWN 12. All HIGH findings are Debian base packages (51 without a fix); none is in the Python dependencies.

### Triage (TRIAGE.md), examples

| Finding | Reachable? | Decision |
|---|---|---|
| Werkzeug 3.1.8 CVE-2026-102598 (MEDIUM) | **Yes**, request parsing | **Rebuild** with 3.1.9 → done in commit `035129a`, shipped as candidate D in TD6 |
| openssl / zlib HIGH (fix exists) | partial / unlikely | Rebuild on a refreshed base, due 2026-12-16 |
| apt HIGH | no (never runs) | time-bounded accept |
| util-linux HIGH (no fix) | no; caps dropped | accept until 2027-01-15 |

A count is not a risk decision: each finding gets reachability, an owner and a date.

## Recovery check

Started the known-good TD4 definition (`c4fad30`) from a temporary git worktree → smoke PASS. Returned to hardened `49f1e22` → smoke + regression PASS. Volumes untouched. This shows the definitions can be replayed; it is not an image rollback (that is TD6).

## Evidence

`evidence/TD05/`: `THREAT_MODEL.md`, `TRIAGE.md`, `sbom.cdx.json`, `vulnerabilities.json`, `scanner-artifacts.sha256`, `contract-before-hardening.txt`, `contract-hardened.txt`, `api-identity.txt`, `root-write-denied.txt`, `tmp-write-allowed.txt`, `known-good-replay.txt`, `checkpoint.txt`, `SHA256SUMS`

## Limitations

- The Docker Desktop daemon is **rootful**. Anyone in the `docker` group has root-equivalent control.
- 61 HIGH OS findings remain until the base image is refreshed.
- Resource exhaustion was not tested.

## Screenshots

![verify_runtime_contract.sh PASS](screenshots/TD05-contract-pass.png)
![root write denied: Read-only file system](screenshots/TD05-write-denied.png)
