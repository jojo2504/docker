# TD06 observations

- Time: 2026-12-02, 17:21Z–17:34Z. Docker Engine 29.9.0, My Laptop.
  I (jojo2504, repository owner) deployed, reviewed and approved interactively.
- Release SHA: `adac0e343f2fee69782496774d6ad69177e9463a` (`release-source.txt`).
- CI: run 46933444979, https://github.com/jojo2504/docker-workshops/actions/runs/46933444979,
  event push, conclusion **success**; jobs validate / publish / supply-chain-release all success.
- P (previous, known-good): `ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`, revision `41eb910e…`.
- D (candidate): `ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:3507d39bdbfcbb2c556029d7bd12ef0dacac3f305c0111adf4b6bdc7ce66f391`, revision `adac0e34…`, version 0.3.0.

## Runbooks (scripts/deploy.sh, scripts/rollback.sh)

- Accept only `ghcr.io/...@sha256:<64 hex>`. `deploy.sh delivery-api:mutable-tag` and even a full-SHA
  *tag* were refused with exit_code=2 and the running image unchanged (`mutable-rejected.txt`).
- State in `deploy/state/` (git-ignored): `current-image`, `previous-image`, and `pending-operation`
  while an operation runs (left behind if interrupted, blocks the next run). Files are replaced with
  `mv` so a reader never sees half-written state.
- Deploy pulls (never builds), recreates only `delivery-api`, checks `.Config.Image`, `/version.git_sha`
  against the image's OCI revision and the runtime contract; on failure it re-activates P and verifies it.
- Rollback recreates the API with P, verifies identity, smoke, runtime contract and the full regression,
  and only then swaps the records.

## CI (.github/workflows/container-delivery.yml at the repository root)

- PRs: `validate` only (pytest, `bash -n`, pinned hadolint, `check_definitions.sh` + `--self-test`
  proving 7 deliberate violations are rejected, image build + run test). `publish` has
  `if: push/dispatch on main` and is the only job with `packages: write`. All actions pinned by SHA.
  No SSH key or host credential exists in CI.
- `publish` pushed tag = full Git SHA, `provenance/sbom: false` so the digest is a single manifest.
- `supply-chain-release`: pulls D, checks its OCI revision = `GITHUB_SHA`, exports a tar and runs pinned
  Trivy (no socket) for CycloneDX SBOM + filtered (fixed HIGH/CRITICAL) JSON, then a gate with
  `.trivyignore.yaml` (dated exceptions from TD05). Gate: `0: Clean`, gate_exit_code=0.
  Filtered findings: 5 fixed HIGH (CVE-2026-103111, -109518, -124851, -84782, -85091), 0 CRITICAL.
  This filtered file is not a complete inventory (TD05's full scan is).
- Deviation: supply-chain and release-candidate are one job because the course's pinned action list
  has upload-artifact but no download-artifact.
- Artifact `release` downloaded to `ci/`; `sha256sum --check artifact-checksums.sha256` OK for
  release.env, sbom.cdx.json, vulnerabilities.json, scan-gate.txt. Artifact git_sha = release SHA,
  artifact run_id = run id, D != P (`candidate.txt`). `buildx imagetools inspect D` confirms the
  manifest (`candidate-imagetools.txt`).

## Approval (APPROVAL.md)

decision=APPROVED by jojo2504 at 2026-12-02T17:32:23Z for exactly D with P as rollback target;
rollback trigger: failed smoke, /version mismatch, CRUD/persistence regression or runtime contract.

## Deploy D

- `initialize-previous.txt`: P recorded as current after its checks passed (one-time).
- `deploy.txt`: P -> D, candidate revision adac0e34…, smoke + runtime contract PASS, state
  current=D, previous=P. Active image = D. `/version` -> git_sha adac0e34…, version 0.3.0.
- `after-smoke.txt` PASS (EXPECTED_GIT_SHA=release SHA); `after-regression.txt` PASS (item 10 survived
  API replacement). Postgres and the data/secret volumes were never recreated.

## Safe regression and rollback

- `regression-before-rollback.txt`: with D active and EXPECTED_GIT_SHA=P's revision:
  `FAIL: /version git_sha expected 41eb910e…, observed adac0e34…`, **exit_code=1**. D still active.
- `rollback.txt`: D -> P, smoke, runtime contract and regression PASS, then state swapped
  (current=P, previous=D).
- `after-rollback-smoke.txt` PASS, `regression-after-rollback.txt` PASS, `rolled-back-release.txt` = P.
  A restart of D would not have changed `/version`; only replacing the image did.
- `checkpoint.txt`: `PASS: active rollback target and recorded CI/release checks agree`.

## Final pack

`evidence/FINAL/integrated-*.txt`: active image P == TD05 scanned digest; smoke + regression PASS.
SBOM for P copied to `final-docker-delivery-pack/security/sbom.cdx.json`.

## Versions to keep straight

The active image after rollback is P, whose OCI source SHA is 41eb910e… (older). The operational
definitions (compose hardening, runbooks, workflow) and this evidence live in newer commits.

## Remaining limitations

- Image rollback does not roll back database data; there was no schema change, so it was safe here.
  A real incompatible migration needs its own backup/restore plan.
- I was both deployer and reviewer, so there was no separation of duties. I injected the TD04
  incident myself (not blind).
- Running locally on a rootful Docker host; GHCR login used the owner's gh token via a temporary
  DOCKER_CONFIG.
