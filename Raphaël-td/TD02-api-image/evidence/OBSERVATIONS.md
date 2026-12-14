# TD2 — Observations

- Host: My Laptop (Windows 11, Docker Desktop 4.49.0, Engine 28.5.1; commands in Ubuntu WSL2 Bash). Course pin expects Engine 29.7.2 — deviation recorded.
- Host port: `127.0.0.1:8081` (Windows 8080 is owned by an Oracle TNS listener, see TD01).
- Captures: 2026-12-02T16:48Z – 16:51Z UTC.

## Definition

`Dockerfile` (two stages):
- **builder**: pinned `python:3.12-slim@sha256:44ff…ec9b`, copies only `requirements.txt`, installs into `/opt/venv` with `pip --require-hashes --only-binary=:all:`.
- **runtime**: same pinned base; `ARG APP_VERSION/GIT_SHA/SOURCE_URL`; OCI `version/revision/source` labels; copies `/opt/venv`, `app/`, `wsgi.py`, `gunicorn.conf.py` only (root-owned, not writable by the app user); creates UID/GID 10001 and secret-reader GID 20001; `USER 10001:10001`; `EXPOSE 8000`; `STOPSIGNAL SIGTERM`; Python-urllib `HEALTHCHECK` on `/healthz` (interval 15s, timeout 3s, 3 retries, start 10s); exec-form `CMD ["gunicorn","--config","gunicorn.conf.py","wsgi:application"]` so Gunicorn is PID 1 and receives SIGTERM directly (graceful_timeout 25s).

`.dockerignore`: excludes VCS/CI metadata, evidence, submissions, final pack, release/deploy state, secrets, local envs, caches, logs, backups, tests, scripts, compose/nginx/db and docs.

### Context finding (FAIL → repaired)
First commit `f3ec22b` leaked `submissions/`, `extensions/` and `PREPARATION.txt` into the build context (superseded-f3ec22b/build-context-files-LEAK.txt) — those folders exist only in this repository, not in the starter where I first tested. Fixed in `ef6507b`; the context proof now lists exactly 7 files (build-context-files.txt): `app/*.py`, `gunicorn.conf.py`, `requirements.txt`, `wsgi.py`.

## Source identity and cache

- Release SHA: **`ef6507b9b1c228cc5a4234d3eaf7d3cb9455265c`** (release-sha.txt), source `https://github.com/Torrk963/docker-delivery`.
- build-first: exit 0, 5 CACHED steps — the builder dependency layer was reused because `requirements.txt` did not change since the `f3ec22b` build; the runtime layers were rebuilt because `GIT_SHA` build-arg changed (it feeds `ENV`/`LABEL`).
- build-second: exit 0, 9 CACHED steps — identical inputs, every step reused.
- Invalidation rule observed: a change in a file that is COPYed (or a build-arg used by a step) invalidates that step and everything after it; source files are copied after the dependency install, so code edits never re-download dependencies.
- Image inspect (image-inspect.txt): `user=10001:10001`, `org.opencontainers.image.revision=ef6507b9…265c`, health check present, `stopsignal=SIGTERM`, exposed `8000/tcp`.

## HTTP contract (local tag, container `td02-api`, label TD02, `--env POSTGRES_PASSWORD=unused-td02-placeholder`)

| Endpoint | Status | Body |
|---|---|---|
| /healthz | 200 | `{"application":"delivery-api","status":"ok"}` |
| /version | 200 | `git_sha` = `ef6507b9…265c`, version 0.2.0 |
| /readyz | 503 | `{"dependency":"postgres","status":"not_ready"}` |

Container health `healthy`, `id` → `uid=10001(app) gid=10001(app)`, binding `127.0.0.1:8081`.
Readiness is slow (~10–15 s) because resolving `postgres` on the default bridge fails only after the resolver timeout (`dns_seconds 14.93`, gaierror). In the scratch run a 10 s curl timeout expired first (curl exit 28); with 30 s the 503 is returned. TD3 puts the API on a user-defined network where Docker DNS answers immediately.

## Registry (PASS)

- GHCR login used a temporary `DOCKER_CONFIG`, token piped from `gh auth token` to `--password-stdin` (never printed, config deleted on exit).
- Pushed `ghcr.io/torrk963/docker-delivery/delivery-api:ef6507b9…265c` (push.txt).
- Registry digest: **`ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded`** (repo-digests.txt). Local tag removed, then pulled by digest (pull-digest.txt).
- Ran by digest (digest-run.txt): `/healthz` 200, `/version.git_sha` = OCI revision label = build SHA → **MATCH**; `/readyz` 503.
- `release.env` contains only `DELIVERY_API_IMAGE=<digest>` and is committed.

## Cleanup
`td02-api` removed (label checked). Tested image kept locally.

## Limitations
- The package is private; pulling on a fresh host needs a `read:packages` login.
- Builds are not bit-for-bit reproducible (timestamps); identity is by Git SHA + registry digest.
