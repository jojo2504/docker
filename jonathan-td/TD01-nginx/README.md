# TD01 - NGINX

Goal: run nginx from an image pinned by digest, inspect it, and see what changes between `stop/start` and `rm/run`.

## Files

- `code/scripts/td01-run.sh`: creates the `td01-web` container on `127.0.0.1:8080` with labels. It refuses to overwrite an existing `td01-web`
- `code/scripts/course-env.sh` + `code/versions.env`: the course's pinned versions (`NGINX_IMAGE`, etc.)

## Re-run

From `code/` (the folder has its own `course-env.sh` and `versions.env`):

```bash
. scripts/course-env.sh
docker pull --platform "$COURSE_IMAGE_PLATFORM" "$NGINX_IMAGE"
bash scripts/td01-run.sh
curl -i http://127.0.0.1:8080/

docker top td01-web     # the process is running
docker port td01-web    # 8080/tcp -> 127.0.0.1:8080
```

For the lifecycle:

```bash
docker inspect -f '{{.Id}}' td01-web
docker stop td01-web && docker start td01-web
docker inspect -f '{{.Id}}' td01-web   # same ID
docker stop td01-web && docker rm td01-web
bash scripts/td01-run.sh
docker inspect -f '{{.Id}}' td01-web   # new ID
```

## What I learned

- image ≠ container: removing the container doesn't remove the image
- a tag can move, a digest (`@sha256:...`) can't
- `127.0.0.1:8080:8080`: only this machine can connect. Without the IP, the port is open on `0.0.0.0`
- `stop` then `start` keeps the same container (same ID). `rm` then `run` creates a new one, even with the same name
- a running process doesn't prove HTTP works, each thing has to be tested separately

| step | ID | HTTP |
|---|---|---|
| start | `812b6939…` | 200 |
| stop | `812b6939…` | fails (curl exit 7) |
| start again | `812b6939…` | 200 |
| rm | gone | fails |
| run | `051b04e6…` | 200 |

Note: the very first request got a *connection reset* because nginx was still starting. The next one was a 200.

At the end I removed only `td01-web`, after checking its `course.lab=TD01` label, without `docker system prune`.
