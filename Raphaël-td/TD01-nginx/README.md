# TD1: First container, lifecycle and loopback exposure

**Date:** 2026-12-02 (UTC) · **Host:** Windows 11 laptop, Docker Desktop 4.49.0 (Engine 28.5.1), commands run in Ubuntu WSL2
**Repository:** `Torrk963/docker-delivery`, branch `coursework`, commit `e478de8`

## Goal

Run one web container from a pinned image. Show which commands prove that it runs, how it is exposed, and what happens to it during stop, start, remove and recreate.

## What I built

`scripts/td01-run.sh` creates one container named `td01-web`:

- Image `nginxinc/nginx-unprivileged:1.29-alpine`, pinned by **digest** (`@sha256:80597010…8705`), never by a mutable tag. The script refuses to run if the image is not digest-pinned.
- Labels `course.lab=TD01` and `course.environment=course-lab`, so I can prove an object is mine before I delete it.
- Published only on **host loopback**: `127.0.0.1:${COURSE_HTTP_PORT}:8080`. It is never published on `0.0.0.0`.
- `--restart no`. The script refuses to run if a `td01-web` container already exists. It does not delete things it cannot prove are mine.

## Steps and results

| Step | Command | Result |
|---|---|---|
| Verify image | `docker image inspect <digest>` | Image ID `sha256:7312fa98…d201` |
| Run | `bash scripts/td01-run.sh` | First attempt **failed** (port 8080 in use, see below); worked on 8081 |
| HTTP | `curl -i http://127.0.0.1:8081/` | `HTTP/1.1 200 OK`, nginx welcome page |
| Process | `docker top td01-web` | nginx master + workers; `id` in image → `uid=101(nginx)`, not root |
| Binding | `docker port td01-web` | `8080/tcp -> 127.0.0.1:8081` (loopback only) |
| Logs | `docker logs td01-web` | Access-log line matching my curl request |

### Lifecycle: predictions written first, then observed

| Step | Container ID | `ps -a` | HTTP | Image |
|---|---|---|---|---|
| original | `8970961b9742…` | Up | 200 | present |
| stop | same | Exited (0) | 000 (curl exit 7) | present |
| start | **same** ID | Up | 200 | present |
| stop + rm | gone | absent | 000 | present |
| recreate with the script | `00f02dec61a2…` (**new** ID) | Up | 200 | same digest |

All predictions matched. `docker start` restarts the **same** container object. `docker rm` deletes the object, but the image (a read-only template) and my script (the definition) survive. So I can always recreate it, and it gets a new ID.

### Test cards

| Card | Type | Check | Result |
|---|---|---|---|
| T1 | negative | Run the script while `td01-web` exists → refused, exit 1 | PASS |
| T2 | positive | Fresh shell (`env -i`) runs the script → exit 0 | PASS |
| T3 | positive | curl on loopback → 200 | PASS |
| T4 | negative | HostIp must be `127.0.0.1`, not a wildcard | PASS |
| T5 | negative | curl after removal fails (exit 7) | PASS |

## Problems and fixes

1. **Port 8080 already taken.** The first run failed with exit 125 (`ports are not available ... 127.0.0.1:8080`). `Get-NetTCPConnection -LocalPort 8080` showed that the Windows Oracle listener `TNSLSNR` owned the port. It is not mine, so I left it alone. Fix: the script reads the host port from `COURSE_HTTP_PORT` (default 8080). I use **8081**. Loopback stays hard-coded.
2. The failed run left a half-created `td01-web` (state `created`). I checked its label `course.lab=TD01` before removing it.
3. During a later replay, port 8081 was held by my own `td02-api` test container. I found it with `docker ps` and its labels, removed it, and the replay passed.

## Evidence

`evidence/TD01/`: `01-verify-docker-image.txt`, `02-run-and-http.txt`, `02a-first-run-port-8080-conflict.txt`, `03-inspect.txt`, `04-predictions.md`, `04-lifecycle.txt`, `05-tests-and-cleanup.txt`, `06b-replay-from-repository-commit.txt`, `SHA256SUMS`

## Limitations

- Host port 8081 instead of the course default 8080.
- Docker Engine 28.5.1 instead of the course pin 29.7.2.
- `docker ps` "Up" does not prove health. Only the HTTP 200 does.

## Screenshots

![td01 running, curl 200](screenshots/TD01-run-curl.png)
![lifecycle: same ID after start, new ID after recreate](screenshots/TD01-lifecycle.png)
