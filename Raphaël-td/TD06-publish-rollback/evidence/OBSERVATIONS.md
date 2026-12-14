# TD6 — Observations

- UTC: 2026-12-02T17:14Z–17:21Z. Docker Engine 28.5.1, Compose v2.40.3-desktop.1, Trivy 0.73.0 in CI, gh 2.105.0.
- Release source SHA: **`16c036e4e5e74451746d580b8dfd95bf485031d5`** (release-source.txt). It contains the Werkzeug 3.1.9 lock from parent commit `035129a` (TD5 triage), `scripts/validate_definitions.py`, the workflow, `deploy.sh` and `rollback.sh`.
- **P** (previous, TD2/TD5 release): `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded`, OCI revision `ef6507b9…265c`.
- **D** (CI candidate): `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:3c5f4e37549bfe6cb4500fa68877661c93b5f14aee53dcbfb69db6cf240f5e17`, OCI revision `16c036e4…31d5`, version 0.3.0.

## Step 1 — P and runbook safety
- P captured from the running container (previous-release.txt). Baseline smoke PASS, regression PASS (item 9).
- `deploy.sh delivery-api:mutable-tag` → `ERROR: refusing ... only an immutable lower-case ghcr.io/...@sha256:<64-hex> digest is accepted`, **exit 2**. `...delivery-api:latest` also exit 2. Running image unchanged == P (mutable-rejected.txt).
- `deploy.sh`: digest-only; refuses to run if `deploy/state/pending-operation` exists; writes a pending marker before any change; pulls (never builds); requires a full 40-char OCI revision; recreates only `delivery-api`; verifies running digest, smoke with `EXPECTED_GIT_SHA`, runtime contract; on failure reactivates the recorded current release. If that recovery also fails, it leaves a `FAILED` marker and exits 3. `rollback.sh`: requires recorded current+previous digests; activates previous; checks smoke, regression and contract; swaps state only after these pass.

## Step 2 — CI
- Static gate `validate_definitions.py`: PASS on the real definitions; REJECT on a mutated model (public postgres 5432, privileged API, proxy not read-only) → exit 1 (validator-pass.txt, validator-reject.txt). CI repeats the negative test on every run.
- Workflow: `validate` (pytest 9 passed, `bash -n`, compose config, gate + negative gate) → `publish` (only job with `packages: write`; Buildx push of one tag = full Git SHA; provenance/sbom attestations off so the digest is a single manifest) → `supply-chain` (`packages: read`; Trivy SBOM + filtered vuln JSON for the exact digest; release gate; checksums; artifact `release`). All actions are pinned to the full SHAs from versions.env. The workflow has no SSH or deploy step.
- Run **46932599411** <https://github.com/Torrk963/docker-delivery/actions/runs/46932599411>: event push, headSha = release SHA, conclusion **success**, jobs validate/publish/supply-chain all success (ci-run.json).

## Step 3 — Artifact and approval
- `gh run download` → evidence/TD06/ci; `sha256sum --check artifact-checksums.sha256`: release.env / sbom.cdx.json / vulnerabilities.json / scan-policy.txt **OK**.
- `release.env`: `image=D`, `git_sha=16c036e4…` = release SHA; D ≠ P (candidate-verification.txt).
- Scan policy (scan-policy.txt): `fixed_critical=0`, `fixed_high=5` (CVE-2026-103111, -109518, -124851, -84782, -85091). All five are Debian base packages, also present in P. This file is filtered to fixed HIGH/CRITICAL, so zero rows would not mean zero risk; TD5 keeps the full scan.
- `docker buildx imagetools inspect D` without login → `401 Unauthorized`. The package is private and needs a login; the later authenticated pull succeeded.
- APPROVAL.md: `decision=APPROVED` by Torrk963 at 2026-12-02T17:18:21Z for exactly D/P/source. **Limitation:** the reviewer is the project owner. The deploy was executed by the Claude Code agent, so the reviewer is not a fully independent team member.

## Step 4 — Deploy D (deploy.txt, after-*.txt)
- GHCR login in a temporary `DOCKER_CONFIG` (token piped from `gh auth token`, never printed, config removed on exit).
- First attempt stopped silently after login: the script was fed through stdin and `gh.exe` consumed the rest of it. No state was written (`deploy/state` absent). Re-run with `gh.exe </dev/null`.
- `--initialize P` (one-time state transition): PASS. `deploy.sh D`: pulled (no build), `git_sha=16c036e4…`, PASS. State `current=D previous=P`.
- Running image = D, `/version` → `{"git_sha":"16c036e4…","version":"0.3.0"}`. smoke PASS, regression PASS (item 10), runtime contract PASS.

## Step 5 — Safe regression + rollback
- With D active, `EXPECTED_GIT_SHA=<P's SHA>` regression → `FAIL regression: git_sha expected ef6507b9… observed 16c036e4…`, **exit_code=1** (regression-before-rollback.txt). Running image still D.
- `rollback.sh` → pulled/activated P, smoke PASS, regression PASS (item 12), contract PASS, state swapped: `current=P previous=D` (rollback.txt, deploy-history.log).
- After rollback: smoke with P's SHA PASS, regression PASS (item 13), running image = P (rolled-back-release.txt).
- Active image after rollback has P's **older** source SHA `ef6507b9…`. The operational definitions (compose, scripts, workflow) are at the newer commit `16c036e4…`. Both are recorded.
- Database volumes untouched throughout; TD3 marker (item 2) present after every transition.

## Live checkpoint (checkpoint.txt)
PASS: current-image = P, running = P, smoke/regression/contract pass, CI checksums OK, APPROVED, deliberate D test exit ≠ 0, ci-run headSha = release SHA.

## Not tested / limitations
- Automatic recovery inside `deploy.sh` for a candidate that fails verification was **not exercised** (D was healthy). The failure path was exercised through the regression + manual rollback instead.
- Image rollback does not roll back data; no schema migration was involved.
- Reviewer independence limited (see above).
