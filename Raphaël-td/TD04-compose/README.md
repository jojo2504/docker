# TD4: One Compose system and a diagnosed failure

**Date:** 2026-12-02 ~16:58–17:02 UTC · **Compose:** v2.40.3-desktop.1 · **Known-good commit:** `c4fad30ec11b1663c5c4de74fff1d65a910197c5`

## Goal

Replace the hand-made TD3 containers with one Compose stack: proxy → API → PostgreSQL. Publish only the proxy. Trace one request and diagnose a failing hop with evidence.

## What I built

**`compose.yaml`** (project `docker-delivery`, 3 services):

| Service | Networks | Host port | Health |
|---|---|---|---|
| `proxy` (nginx-unprivileged, digest-pinned) | edge | **only** `127.0.0.1:8081 → 8080` | `/nginx-health` |
| `delivery-api` (TD2 digest) | edge + data | none (`expose: 8000`) | `/healthz` |
| `postgres` (digest-pinned) | data | none | `pg_isready` |

- `data` network is `internal: true`, so the database has no route out.
- TD3 volumes are reused as `external: true`, so Compose can never create an empty replacement or delete them.
- Password stays a read-only volume file (`POSTGRES_PASSWORD_FILE`); there is no value in YAML or `.env`.
- Health-aware start order: postgres healthy → api healthy → proxy.
- `restart: unless-stopped`, `stop_grace_period` (30 s for Gunicorn's 25 s graceful stop), memory/CPU/PID limits.

**`nginx/nginx.conf`**: resolves `delivery-api` through Docker DNS (`127.0.0.11`, `valid=10s`) with a variable upstream, so a recreated API (new IP) is found without restarting the proxy.

**`scripts/regression.sh`**: checks isolation, creates an item, **recreates the API**, checks the item survived, the TD3 marker is still there and `git_sha` matches.

## Steps and results

| Step | Result |
|---|---|
| Migration | Removed only the `course.lab=TD03` containers/network (labels checked); volumes kept; `compose config --quiet` exit 0 |
| `docker compose up --wait` | all 3 healthy; `/healthz` ok, `/readyz` ready, `/version` = `ef6507b9…` |
| Old data | TD3 marker item 2 and SQL row 1 still present |
| smoke + regression | PASS; item 3 survived API recreation (`511d2007` → `f2e899c7`) |
| **DB down test** | `stop postgres` → `/healthz` **200** (liveness is process-only), `/readyz` **503**; `start postgres` → both 200, API never restarted |

## Incident: controlled proxy fault

I worked alone, so I injected the fault myself (the cause was known before diagnosis). The real output was recorded anyway:

1. **Symptom** (16:59:46Z): `GET /healthz` through the proxy → **502**. `docker compose ps` still showed all three containers `healthy`, so ps alone did not reveal the problem.
2. **Proxy log:** `connect() failed (111: Connection refused) ... upstream: "http://172.21.0.2:8001/healthz"`.
3. **Hypotheses tested:**
   - API or DB down? **No**: from the proxy's network, `delivery-api:8000/readyz` → ready, and `pg_isready` → accepting.
   - DNS or network problem? **No**: the name resolved to the right IP, and port 8000 works.
   - Wrong upstream port? **Yes**: 8001 refuses while 8000 answers on the same IP. `git diff` shows `8000 → 8001`.
4. **Smallest repair:** restore that one line and recreate **only** the proxy (`--no-deps`). The API and DB container IDs did not change.
5. **After:** `/healthz` 200, smoke PASS, regression PASS (item 4).

## Evidence

`evidence/TD04/`: `01-migrate-from-td03.txt`, `02-up.txt`, `03-baseline.txt`, `incident-*.txt`, `proxy-diff.txt`, `04-repair.txt`, `05-smoke-regression-after-repair.txt`, `06-readiness-vs-liveness-db-down.txt`, `resolved-compose.yaml`, `SHA256SUMS`

## Limitations

- The incident was self-injected; the **blind** diagnosis part is still pending (partner/instructor).
- Not tested: resource-limit exhaustion and host reboot.
- Compose v2.40.3 instead of the course pin 5.5.0.

## Screenshots

![docker compose ps: three healthy services, only proxy has a port](screenshots/TD04-compose-ps.png)
![incident: 502 and proxy log Connection refused](screenshots/TD04-incident-502.png)
![db down: healthz 200, readyz 503](screenshots/TD04-db-down.png)
