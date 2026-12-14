# TD02 observations

Host: My Laptop (Arch Linux, Docker Engine 29.9.0, Compose 5.6.0, buildx 0.39.1).
I did this work on 2026-12-02, UTC times are in the files.

## Build definition

- Dockerfile: two stages on the pinned `python:3.12-slim@sha256:44ff…ec9b`.
  `builder` copies only `requirements.txt` and installs it with
  `pip --require-hashes --only-binary=:all:` into `/opt/venv`. `runtime` copies
  `/opt/venv`, `gunicorn.conf.py`, `wsgi.py` and `app/*.py`, runs as `10001:10001`,
  exposes 8000, has a 5 s bounded `/healthz` HEALTHCHECK, and starts Gunicorn in
  exec form (`wsgi:application`) so Gunicorn is PID 1 and receives SIGTERM.
- `.dockerignore`: effective context proven in `effective-context.txt` — only
  `.dockerignore`, `Dockerfile`, `app/*.py`, `gunicorn.conf.py`, `requirements.txt`,
  `wsgi.py` reach the daemon. Git metadata, `.env*`, secrets, evidence, release.env,
  backups, tests, scripts, venvs and caches are excluded.

## First candidate failed (kept in attempt1-32312ff/)

- Commit `32312ff4a8c402928ce3b7b01d8cdf5dbd5c00d8` built, but the container exited:
  `PermissionError: [Errno 13] Permission denied: '/app/gunicorn.conf.py'`
  (`attempt1-32312ff/first-run-failure-logs.txt`). Health status was `unhealthy`,
  all three curls returned code `000`.
- Cause: the checkout files are mode 0600 on this host; COPY preserved the mode, and
  root-owned 0600 files are unreadable for UID 10001.
- Fix (commit `41eb910ec55c20f76387060a22d84597e08be34d`): `COPY --chmod=0644` and a
  pre-created 0755 `/app/app` directory. The image no longer depends on the builder's
  umask. Symbolic `--chmod=u=rwX,go=rX` was rejected by the frontend (octal only).
- Note: an earlier attempt with the legacy builder (buildx was not installed) lost its
  cache after a `docker image prune -f` removed the dangling builder-stage images.
  buildx was then installed and all kept logs are BuildKit logs.

## Cache / reproducibility (release SHA 41eb910…)

| Build | File | CACHED steps | Image ID |
|---|---|---|---|
| first | build-first.txt | 5 (base layers reused from attempt 1) | sha256:956b00b7… |
| second, same source | build-second.txt | 9 / 9 | sha256:956b00b7… (identical) |
| one comment added to `app/__init__.py` | build-source-change.txt | 8 / 9: only `COPY app/*.py` re-ran | sha256:a9ed1bca… |
| back to committed source | build-final.txt | 9 / 9 | sha256:956b00b7… |

The dependency install (`builder 4/4`) stayed cached when source changed, because
only `requirements.txt` is copied before it. Attempt 1 (cold build) and its warm
rebuild gave different image IDs (`a3a4d671…` vs `9ab0d723…`): a cold rebuild is
not bit-for-bit reproducible (file timestamps in the venv), which is why identity is
carried by the Git SHA label and the registry digest, not by a rebuild.

## Image inspection (image-inspect.txt)

- `user=10001:10001`
- labels: `org.opencontainers.image.revision=41eb910ec55c20f76387060a22d84597e08be34d`,
  `source=https://github.com/jojo2504/docker-workshops`, `version=0.2.0`
- healthcheck interval 15 s, timeout 5 s, start-period 10 s, retries 3;
  `cmd=["gunicorn","--config","gunicorn.conf.py","wsgi:application"]`, `stopsignal=SIGTERM`.

## Runtime contract (td02-api, 127.0.0.1:8080 -> 8000, placeholder password)

- `/healthz` 200 `{"status":"ok"}`; `/version` 200, `git_sha` = `41eb910…` = build revision;
  `/readyz` 503 `{"status":"not_ready","dependency":"postgres"}` — expected, no database.
- `docker exec td02-api id` → `uid=10001(app) gid=10001(app)`; `docker top` shows
  Gunicorn master + 2 workers as UID 10001. Health: `healthy`. Port: `8000/tcp -> 127.0.0.1:8080`.

## Registry (GHCR) — PASS

- Repository switched to private before publishing; package visibility: `private`.
- Login used a temporary `DOCKER_CONFIG` and `--password-stdin`; the token never
  appeared in an argument or file kept on disk.
- Pushed `ghcr.io/jojo2504/docker-workshops/delivery-api:41eb910…` (`push.txt`),
  registry digest `sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`
  (`repo-digests.txt`, `registry-manifest.txt` from `docker buildx imagetools inspect`).
- Ran by digest (`digest-run.txt`): same 200/200/503 results, `/version.git_sha` =
  OCI revision label = Git HEAD = `41eb910…`.
- `release.env`: `DELIVERY_API_IMAGE=ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28…`.

## Cleanup

Only the TD02-labelled `td02-api` container was removed (label checked first).
The tested image and evidence remain. `checksums.sha256` covers the evidence files.
