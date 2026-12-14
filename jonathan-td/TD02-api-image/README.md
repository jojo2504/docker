# TD02 - API to Image

Goal: build an image of the supplied Flask/Gunicorn API. It has to be multi-stage and non-root, with OCI labels and the Git SHA. Then publish it to GHCR and use it by its digest.

Resulting image (called **P** from here on):
`ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`

## Files

- `code/Dockerfile`: `builder` stage (venv + `pip --require-hashes`) then `runtime` stage (UID 10001, labels, HEALTHCHECK on `/healthz`, `CMD` in exec form)
- `code/.dockerignore`: everything the image doesn't need is excluded (`.git`, `secrets/`, tests, scripts…)
- `code/release.env`: `DELIVERY_API_IMAGE=...@sha256:...`, reused by every later lab

## Commands

Run from the project root (with the app, the `Dockerfile` and the scripts):

```bash
. scripts/course-env.sh
docker build --platform "$COURSE_IMAGE_PLATFORM" \
  --build-arg "PYTHON_IMAGE=$PYTHON_IMAGE" \
  --build-arg "GIT_SHA=$(git rev-parse HEAD)" --build-arg APP_VERSION=0.2.0 \
  -t delivery-api:local .

docker run -d --name td02-api -p 127.0.0.1:8080:8000 \
  -e POSTGRES_PASSWORD=unused delivery-api:local
curl -s http://127.0.0.1:8080/healthz    # 200
curl -s http://127.0.0.1:8080/version    # 200, with the git_sha
curl -s http://127.0.0.1:8080/readyz     # 503: expected, no database yet
docker exec td02-api id                  # uid=10001
docker rm -f td02-api
```

To publish, I pushed the image to GHCR with a temporary login (`DOCKER_CONFIG=$(mktemp -d)`, token passed with `--password-stdin`). Then I took the digest from the push output and wrote it to `release.env`. The `git_sha` from `/version`, the `org.opencontainers.image.revision` label and `git rev-parse HEAD` must all match.

## What I learned

- Git SHA = identity of the code, tag = a name that can move, digest = the exact bytes of the image
- `requirements.txt` is copied before the code, so changing the code doesn't re-run `pip install`. The cache test shows it (8/9 steps cached after changing `app/`)
- `CMD ["gunicorn", ...]`: gunicorn is PID 1 and gets SIGTERM directly
- HEALTHCHECK on `/healthz`, not `/readyz`, otherwise a missing database would kill the container
- two builds of the same commit don't give the same digest (timestamps). So we deploy the tested digest and never rebuild to redeploy

## Problems

1. On the first try the container crashed with `PermissionError: '/app/gunicorn.conf.py'`. On my machine the files are `0600`, and `COPY` keeps that mode, so UID 10001 couldn't read them. Fix: `COPY --chmod=0644`. The traces are in `evidence/attempt1-32312ff/`
2. buildx wasn't installed and Docker was using the legacy builder. I installed it
