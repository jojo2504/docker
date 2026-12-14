# TD2: Build a non-root image and publish it by digest

**Date:** 2026-12-02 16:48–16:51 UTC · **Host:** Docker Desktop 4.49.0 / Engine 28.5.1, WSL2 · **Port:** 127.0.0.1:8081
**Release commit:** `ef6507b9b1c228cc5a4234d3eaf7d3cb9455265c`

## Goal

Turn the Flask/Gunicorn API into an OCI image that is reproducible, runs as non-root and carries its source identity. Push it to a registry and run it by its **immutable digest**.

## What I built

**`Dockerfile`** (multi-stage):

- **builder** stage: pinned `python:3.12-slim@sha256:44ff…ec9b`. It copies only `requirements.txt` and installs into `/opt/venv` with `pip --require-hashes --only-binary=:all:`, so every dependency is hash-checked.
- **runtime** stage: same pinned base, with build args `APP_VERSION`, `GIT_SHA` and `SOURCE_URL` turned into OCI labels (`org.opencontainers.image.revision`, `version`, `source`). It copies only the venv plus `app/`, `wsgi.py` and `gunicorn.conf.py`, all owned by root and read-only to the app.
- User `10001:10001` plus group `20001` (later used to read the DB password file). `USER 10001:10001`.
- `EXPOSE 8000`, `STOPSIGNAL SIGTERM` and a Python `HEALTHCHECK` on `/healthz`.
- Exec-form `CMD ["gunicorn", ...]`, so Gunicorn is PID 1 and receives SIGTERM directly.

**`.dockerignore`**: keeps only the 7 files the build needs out of the whole project.

**`release.env`**: `DELIVERY_API_IMAGE=ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503be…2ded` (committed).

## Steps and results

| Step | Result |
|---|---|
| Build 1 | exit 0. The dependency layer was reused (requirements unchanged); runtime layers rebuilt because `GIT_SHA` changed |
| Build 2 (same inputs) | exit 0, all 9 steps CACHED |
| `docker image inspect` | `user=10001:10001`, revision label = `ef6507b9…`, healthcheck present, `stopsignal=SIGTERM` |
| Run locally (`td02-api`) | `/healthz` 200, `/version` → `git_sha=ef6507b9…`, `/readyz` **503** (no DB yet, expected) |
| `id` in container | `uid=10001(app) gid=10001(app)`, health `healthy` |
| Push to GHCR | tag = full Git SHA |
| Registry digest | `sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded` |
| Delete local tag, **pull by digest**, run | `/version.git_sha` = OCI label = build SHA → **MATCH** |

**Cache rule observed:** changing a file that is COPYed (or a build arg used by a step) invalidates that step and every step after it. Source code is copied *after* the dependency install, so a code edit never re-downloads dependencies.

**Source revision vs image ID vs tag vs digest:**
- The Git SHA identifies the source.
- The image ID is the local config hash.
- The tag is a mutable name.
- The registry digest is the immutable content address. Only the digest is used for deployment.

## Problems and fixes

1. **Build-context leak (FAIL → fixed).** The first commit `f3ec22b` sent `submissions/`, `extensions/` and `PREPARATION.txt` into the build context. Those folders exist only in this repository. I fixed `.dockerignore` in `ef6507b`; the context now lists exactly 7 files.
2. `/readyz` was slow (~15 s) on the default bridge: the DNS lookup of `postgres` failed only after a timeout. A 10 s curl timeout expired first; with 30 s the 503 came back. TD3 fixes this with a user-defined network.
3. The GHCR login used a temporary `DOCKER_CONFIG`. The token was piped from `gh auth token` and never printed or saved.

## Evidence

`evidence/TD02/`: `build-first.txt`, `build-second.txt`, `build-context-files.txt`, `image-inspect.txt`, `healthz/readyz/version.json`, `push.txt`, `repo-digests.txt`, `pull-digest.txt`, `digest-run.txt`, `release-sha.txt`, `superseded-f3ec22b/` (the leak), `SHA256SUMS`

## Limitations

- The GHCR package is private, so a fresh host needs a `read:packages` login to pull.
- Builds are not bit-for-bit reproducible (timestamps). Identity is Git SHA + registry digest.

## Screenshots

![docker image inspect: user 10001 and OCI labels](screenshots/TD02-image-inspect.png)
![GHCR package page showing the digest](screenshots/TD02-ghcr-package.png)
