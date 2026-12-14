# TD06 - Publish & Rollback

Goal: CI builds and scans **one** candidate D from one commit. Someone approves it, then the host deploys it by digest, without rebuilding. Then a test is made to fail on purpose and we go back to P.

|               | digest                    | commit     | version |
| ------------- | ------------------------- | ---------- | ------- |
| P (before)    | `…@sha256:63c40d28…f6ac8` | `41eb910e` | 0.2.0   |
| D (candidate) | `…@sha256:3507d39b…f391`  | `adac0e34` | 0.3.0   |

CI run: 46933444979 (success).

## Files

- `code/container-delivery.yml`: the GitHub Actions workflow (it was in `.github/workflows/` at the project root). Jobs: `validate`, `publish`, `supply-chain-release`
- `code/scripts/deploy.sh`: only accepts `ghcr.io/...@sha256:<64 hex>`, checks after deploying and puts P back if something fails
- `code/scripts/rollback.sh`: puts P back, checks everything, then updates `deploy/state/`
- `code/scripts/check_definitions.sh`: static rules (no privileged, no socket, loopback-only ports…) + `--self-test` on 7 cases that must be rejected
- `code/.trivyignore.yaml`: the 5 dated CVE exceptions
- `code/APPROVAL.md`: the approval, naming D and P exactly

## Commands

Run from the project root (with the app, the `Dockerfile` and the scripts):

```bash
bash scripts/check_definitions.sh && bash scripts/check_definitions.sh --self-test
bash scripts/deploy.sh delivery-api:latest; echo $?    # rejected (exit 2), not a digest

bash scripts/deploy.sh "ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:3507d39bdbfcbb2c556029d7bd12ef0dacac3f305c0111adf4b6bdc7ce66f391"
curl -s http://127.0.0.1:8080/version    # 0.3.0, adac0e34
bash scripts/rollback.sh
cat deploy/state/current-image           # P again
```

Pulling needs a GHCR login: I use a temporary `DOCKER_CONFIG` and `gh auth token | docker login ghcr.io --password-stdin`.

The deliberate failure: run `regression.sh` on D while expecting P's SHA. Output: `FAIL: /version git_sha expected 41eb910e…, observed adac0e34…`. After the rollback, the same command passes.

## What I learned

- build once and deploy the tested artifact. Rebuilding the same commit gives different bytes
- rollback = start the previous image again, not restart the current one. And it doesn't roll the database back
- PRs never publish, only the `publish` job has `packages: write`, and actions are pinned by SHA
- CI has no access to the server: it publishes, and the host pulls the image

## Differences from the assignment

- the workflow is at the repo root, otherwise GitHub doesn't run it
- supply-chain and release are in the same job, because the allowed action list didn't include `download-artifact`
- the Python tests run in a Python 3.12 container, because my Python 3.14 has no `psycopg-binary 3.2.9` wheel

## Towards Kubernetes

digest → Pod `image:`, `/healthz` → livenessProbe, `/readyz` → readinessProbe, secret file → Secret mounted as a file, pgdata volume → PVC, UID/cap_drop/read-only → `securityContext`. There's no equivalent of `depends_on`: readiness probes and retries replace it.
