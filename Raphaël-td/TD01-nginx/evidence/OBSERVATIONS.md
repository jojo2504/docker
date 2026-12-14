# TD1 — Observations

- Host: My Laptop, Windows 11 + Docker Desktop 4.49.0, commands run from Ubuntu (WSL2) Bash.
- Docker Engine 28.5.1 (client 28.5.1), `server=docker-desktop os=linux`. Course pin expects Engine 29.7.2: **version deviation recorded**, all commands below worked on 28.5.1.
- First capture: 2026-12-02T16:25:46Z (UTC). Steps 1–5 were first run in a scratch copy of the starter (commit `a82476b`, not pushed). The identical script (same sha256 `9162453d…46db`) was then committed to the project repository as **`e478de8b5fd022bdb70d8691293de22466b4de30`** and replayed from a fresh shell (06b-replay-from-repository-commit.txt: exit 0, HTTP 200, loopback binding, then removed).
- 06a records an honest replay failure: `Bind for 127.0.0.1:8081 failed: port is already allocated` because my own TD02 test container (`td02-api`, label TD02) still held the port. It was identified by `docker ps` with labels, removed, and the replay passed.
- Image: `nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`, local image ID `sha256:7312fa98595737958df41e20f21a2880dd9775f455c6bf76e638024dc755d201` (01-verify-docker-image.txt).

## Deviation: host port 8081 instead of 8080 (FAIL then repaired)

The first `bash scripts/td01-run.sh` failed with exit 125:
`ports are not available: exposing port TCP 127.0.0.1:8080 ... bind: An attempt was made to access a socket in a way forbidden by its access permissions` (02a-first-run-port-8080-conflict.txt).
Owner check (Windows `Get-NetTCPConnection -LocalPort 8080`): PID 4524 `TNSLSNR` (Oracle listener) — not a Docker object and not mine, so it was left untouched.
The half-created `td01-web` (state `created`, label `course.lab=TD01`) was removed after checking its label (02b-cleanup-failed-object.txt).
Repair: the script takes the host side from `COURSE_HTTP_PORT` (default 8080); on this laptop `COURSE_HTTP_PORT=8081`. Loopback `127.0.0.1` is hard-coded and the container port stays 8080.

## Which command proves what (03-inspect.txt)

| Claim | Proof |
|---|---|
| Process runs | `docker top td01-web` lists the nginx master + workers (user name `statd` comes from the Docker VM's name lookup; `docker run --rm --entrypoint id` on the same image prints `uid=101(nginx)`, so not root) |
| Host binding is loopback | `docker port td01-web` → `8080/tcp -> 127.0.0.1:8081`; inspect `PortBindings` HostIp `127.0.0.1` |
| HTTP succeeds | `curl` → `HTTP/1.1 200 OK`, nginx welcome page; matching access-log line in `docker logs` |

`docker ps` "Up" alone is not proof of health; only the curl result proves HTTP.

## Lifecycle (04-predictions.md written before, 04-lifecycle.txt actual)

| Step | Container ID | `ps -a` | HTTP | Image |
|---|---|---|---|---|
| original | `8970961b9742…670e` | Up | 200 | present |
| stop | same `8970961b9742…` | Exited (0) | 000, curl exit 7 | present |
| start | same `8970961b9742…` → **SAME** | Up | 200 | present |
| stop + rm | — (gone) | absent | 000, curl exit 7 | present (`sha256:7312fa…`) |
| recreate via script | `00f02dec61a2…8a6c` → **DIFFERENT** | Up | 200 | same pinned digest |

All predictions matched the observations.

**Why:** `docker start` restarts the *same* container object (same writable layer, same ID); only the process was stopped. `docker rm` deletes the object; the script then creates a *new* object from the image, so Docker assigns a new ID. The image is a separate, read-only template, so it survives container removal.

## Test cards (05-tests-and-cleanup.txt)

| Card | Type | Command | Exit | Result |
|---|---|---|---|---|
| T1 | negative | `td01-run.sh` while `td01-web` exists | 1 | PASS (refused) |
| T2 | positive | fresh-shell `env -i ... bash scripts/td01-run.sh` | 0 | PASS |
| T3 | positive | `curl` loopback while running | 0, 200 | PASS |
| T4 | negative | HostIp must be `127.0.0.1` (no wildcard) | 0 | PASS |
| T5 | negative | `curl` after removal | 7, 000 | PASS (fails as expected) |

## Clean host

`td01-web` stopped and removed after checking `course.lab=TD01`; image and script remain. No `docker system prune` used. Live checkpoint: `bash -n` 0, container absent, image present.

## Limitations

- Host port is 8081 on this laptop (Oracle owns 8080); same contract otherwise.
- Engine version differs from course pin (28.5.1 vs 29.7.2).
