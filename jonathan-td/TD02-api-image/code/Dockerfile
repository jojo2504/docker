# syntax=docker/dockerfile:1.7

# Frozen by the semester version manifest. Students may override this build
# argument only with another instructor-approved digest.
ARG PYTHON_IMAGE=python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

# ---------------------------------------------------------------------------
# Stage 1: builder. Resolves and installs the hash-locked dependency graph
# into an isolated virtual environment. Nothing from this stage reaches the
# runtime image except /opt/venv.
# ---------------------------------------------------------------------------
FROM ${PYTHON_IMAGE} AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1
WORKDIR /build
COPY requirements.txt ./

# Only requirements.txt is copied before this layer, so editing application
# source never invalidates the (slow) dependency install cache.
# --require-hashes refuses any package whose archive hash differs from the lock;
# --only-binary avoids running arbitrary sdist build scripts.
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir --require-hashes \
       --only-binary=:all: --requirement requirements.txt

# ---------------------------------------------------------------------------
# Stage 2: runtime. Same pinned base, no build tooling, no pip cache, non-root.
# ---------------------------------------------------------------------------
FROM ${PYTHON_IMAGE} AS runtime

ARG APP_VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG SOURCE_URL=unknown

# OCI identity: which version, which source repository, which exact commit.
LABEL org.opencontainers.image.title="delivery-api" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.source="${SOURCE_URL}" \
      org.opencontainers.image.revision="${GIT_SHA}"

ENV PATH="/opt/venv/bin:${PATH}" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_VERSION="${APP_VERSION}" \
    GIT_SHA="${GIT_SHA}"

# Dedicated unprivileged identity. No home directory, no login shell.
RUN groupadd --system --gid 10001 app \
    && useradd --system --uid 10001 --gid 10001 --no-create-home \
       --home-dir /nonexistent --shell /usr/sbin/nologin app \
    && install -d -m 0755 -o root -g root /app/app

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
# Only the files the API needs at runtime. They stay root-owned (read-only
# for UID 10001). --chmod normalises modes so the image does not depend on the
# builder's umask: a checkout with 0600 files would otherwise be unreadable.
# /app/app is pre-created 0755 above so --chmod only applies to the files.
COPY --chmod=0644 gunicorn.conf.py wsgi.py ./
COPY --chmod=0644 app/*.py ./app/

USER 10001:10001
EXPOSE 8000

# Docker sends SIGTERM on stop. Gunicorn is PID 1 (exec form, no shell
# wrapper), receives it directly and drains workers within graceful_timeout
# (25 s, see gunicorn.conf.py) before the runtime's stop grace period expires.
STOPSIGNAL SIGTERM

# Bounded liveness probe: stdlib only (no curl in the image), 3 s timeout,
# checks /healthz only - readiness (database) is a separate concern.
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=3).status == 200 else 1)"]

CMD ["gunicorn", "--config", "gunicorn.conf.py", "wsgi:application"]
