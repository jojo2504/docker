# syntax=docker/dockerfile:1.7

# Frozen by the semester version manifest. Students may override this build
# argument only with another instructor-approved digest.
ARG PYTHON_IMAGE=python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

# ---------------------------------------------------------------------------
# Builder: resolve the hash-locked dependency graph into a self-contained
# virtual environment. Only requirements.txt is in this stage, so source edits
# never invalidate the dependency layer cache.
# ---------------------------------------------------------------------------
FROM ${PYTHON_IMAGE} AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1
WORKDIR /build
COPY requirements.txt ./
RUN python -m venv /opt/venv \
 && /opt/venv/bin/python -m pip install --no-cache-dir --require-hashes \
      --only-binary=:all: --requirement requirements.txt

# ---------------------------------------------------------------------------
# Runtime: same pinned base, no build tooling, no tests, non-root UID/GID 10001.
# ---------------------------------------------------------------------------
FROM ${PYTHON_IMAGE} AS runtime

ARG APP_VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG SOURCE_URL=unknown

LABEL org.opencontainers.image.title="delivery-api" \
      org.opencontainers.image.description="ESILV Docker DevOps course delivery API (Flask/Gunicorn)" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.source="${SOURCE_URL}"

ENV PATH="/opt/venv/bin:${PATH}" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_VERSION="${APP_VERSION}" \
    GIT_SHA="${GIT_SHA}"

# Fixed numeric identity. GID 20001 is the secret-reader group that may read
# the mounted PostgreSQL password file (granted at runtime with group_add).
RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid 10001 --no-create-home \
      --home-dir /nonexistent --shell /usr/sbin/nologin app \
 && groupadd --system --gid 20001 secret-readers

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
# Root-owned, read-only for the runtime user: the API cannot rewrite its code.
COPY app/ ./app/
COPY wsgi.py gunicorn.conf.py ./

USER 10001:10001
EXPOSE 8000

# Gunicorn is PID 1 (exec form) and receives SIGTERM directly: the master stops
# accepting connections and lets workers finish within graceful_timeout (25s).
STOPSIGNAL SIGTERM

# Liveness only: process answers /healthz; it never touches PostgreSQL.
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import sys,urllib.request; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2).status == 200 else 1)"]

CMD ["gunicorn", "--config", "gunicorn.conf.py", "wsgi:application"]
