# TD6: CI release by digest, deploy and rollback

**Date:** 2026-12-02 17:14–17:21 UTC · **Release source:** `16c036e4e5e74451746d580b8dfd95bf485031d5` · **CI run:** [46932599411](https://github.com/Torrk963/docker-delivery/actions/runs/46932599411)

| | Image | Source |
|---|---|---|
| **P** (previous known-good) | `…/delivery-api@sha256:6bb503be…2ded` | `ef6507b9…` (v0.2.0) |
| **D** (CI candidate) | `…/delivery-api@sha256:3c5f4e37…5e17` | `16c036e4…` (v0.3.0, Werkzeug 3.1.9) |

## Goal

CI builds once. A human approves digest D. The host pulls D (never builds) and runs smoke and regression checks. If something fails, it returns to the known-good P and verifies it.

## CI workflow (`.github/workflows/container-delivery.yml`)

1. **validate** (also on PRs): pytest (9 passed), `bash -n` on scripts, `compose config`, plus my static gate `scripts/validate_definitions.py`. The gate is also run on a **deliberately broken** model (public DB port, privileged API) and must reject it.
2. **publish**: the only job with `packages: write`. Buildx pushes one tag = the full Git SHA and outputs the digest.
3. **supply-chain**: Trivy SBOM + vulnerability JSON for the **exact digest**; release gate (block on any fixed CRITICAL); `release.env`; checksums; uploaded artifact `release`.

The default permission is read-only, all actions are pinned to full commit SHAs, and there is **no SSH/deploy step** in CI.

## Deploy and rollback scripts

- **`scripts/deploy.sh DIGEST`**: accepts only `ghcr.io/...@sha256:<64 hex>`; refuses if a previous operation is pending; writes a pending marker first; pulls; requires a full OCI revision; recreates only `delivery-api`; checks running digest + smoke + runtime contract; on failure re-activates the recorded current release.
- **`scripts/rollback.sh`**: activates the recorded previous digest, runs smoke + regression + contract, and swaps `current`/`previous` state **only after** those pass.

## Steps and results

| Step | Result |
|---|---|
| Baseline on P | smoke PASS, regression PASS |
| `deploy.sh delivery-api:mutable-tag` and `:latest` | **refused, exit 2**; running image unchanged |
| Static gate on real definitions / mutated model | PASS / **REJECT** (3 violations), exit 1 |
| CI run 46932599411 | push on release SHA, validate/publish/supply-chain all **success** |
| Downloaded artifact | `sha256sum --check` all OK; `release.env` image = D, git_sha = release SHA; D ≠ P |
| Scan policy | fixed CRITICAL 0, fixed HIGH 5 (Debian base, same as P) |
| Approval | `APPROVAL.md`: **APPROVED** by Torrk963, 17:18:21Z, for exactly D/P/source |
| `deploy.sh D` | pulled (no build), `/version` = `16c036e4…`, smoke + regression + contract PASS |
| **Failure detection** | With D running, regression expecting P's SHA → `FAIL ... expected ef6507b9 observed 16c036e4`, **exit 1** |
| `rollback.sh` | P active again, smoke + regression + contract PASS, state `current=P previous=D` |

The database volumes were untouched throughout; the TD3 marker was present after every transition. **An image rollback does not roll back data.**

## Evidence

`evidence/TD06/`: `ci-run.json`, `ci/` (release.env, sbom, vulnerabilities, scan-policy, checksums), `candidate-verification.txt`, `APPROVAL.md`, `mutable-rejected.txt`, `validator-pass.txt`, `validator-reject.txt`, `deploy.txt`, `regression-before-rollback.txt`, `rollback.txt`, `rolled-back-release.txt`, `deploy-history.log`, `checkpoint.txt`, `SHA256SUMS`

## Limitations

- The "unhealthy release" was simulated as a release-identity mismatch. The automatic recovery path inside `deploy.sh` was not exercised, because D was healthy.
- The reviewer is the repository owner, so this was not an independent review.
- After the rollback, P (still Werkzeug 3.1.8) is active. D should be redeployed after review.
- The GHCR package is private: an anonymous `imagetools inspect` returns 401.

## Screenshots

![GitHub Actions run 46932599411: three green jobs](screenshots/TD06-ci-run.png)
![deploy refuses mutable tag](screenshots/TD06-mutable-refused.png)
![rollback PASS back to P](screenshots/TD06-rollback.png)
