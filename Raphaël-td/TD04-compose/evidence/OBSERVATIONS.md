# TD4 — Observations

- Host: My Laptop, Docker Engine 28.5.1, Compose v2.40.3-desktop.1 (course pin expects Compose 5.5.0 — deviation recorded). Proxy on `127.0.0.1:8081` (Oracle owns 8080).
- Known-good definition SHA: **`c4fad30ec11b1663c5c4de74fff1d65a910197c5`** (known-good-sha.txt): `compose.yaml`, `nginx/nginx.conf`, `scripts/regression.sh`.
- API digest: `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded` (git_sha `ef6507b9…265c`).

## Model (resolved-compose.yaml)

- 3 services. Only `proxy` has `ports` → `host_ip: 127.0.0.1, published: "8081"`.
- Networks: `edge` (proxy ↔ api) and `data` (api ↔ postgres, `internal: true`, no outside route).
- TD3 volumes reused as `external: true` (`docker-delivery_pgdata`, `docker-delivery_course-secret`). Compose can neither create an empty replacement nor delete them.
- The password reaches both services as a read-only volume file (`POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password.txt`). There is no value in YAML or `.env`. API gets `group_add: 20001`.
- Health-aware ordering: postgres `pg_isready` → api `service_healthy` (`/healthz`) → proxy `service_healthy`. The proxy has its own `/nginx-health` liveness route.
- `restart: unless-stopped`, `stop_grace_period` 30s/30s/10s (Gunicorn graceful 25s), memory/CPU/PID limits on all three.
- Nginx resolves `delivery-api` through Docker DNS `127.0.0.11` with `valid=10s` and a variable upstream, so a recreated API (new IP) is found without restarting the proxy. The regression proves this: the API is recreated and the next proxied request succeeds.

## Migration from TD3 (01-migrate-from-td03.txt)
Checked labels `course.lab=TD03` on `delivery-api`, `postgres`, `td03-private`, removed them only, volumes kept. `docker compose config --quiet` exit 0.

## Known-good baseline (02-up.txt, 03-baseline.txt)
`up --wait` exit 0, all healthy. `/healthz` ok, `/readyz` ready, `/version` git_sha `ef6507b9…`. TD3 marker item 2 and SQL row 1 still present (data predates the stack). smoke PASS, regression PASS (item 3 survived API recreation `511d2007` → `f2e899c7`).

## Incident (self-injected — partner/blind part PENDING)

I worked alone and had no partner to inject a hidden fault. I injected one reversible proxy→API fault myself, so **the cause was known before diagnosis**. The blind-diagnosis part of the exercise is **PENDING** a partner/instructor injection. The evidence below is real output.

- First UTC observation: `2026-12-02T16:59:46Z` (incident-start.txt).
- Failed request: `GET /healthz` through proxy → **502** (incident-status.txt, incident-body.txt).
- Service state: all three `Up (healthy)` — the proxy health route `/nginx-health` stays 200, so `docker compose ps` alone did not reveal the fault (incident-ps.txt).
- Proxy log: `connect() failed (111: Connection refused) while connecting to upstream ... upstream: "http://172.21.0.2:8001/healthz"` (incident-proxy-logs.txt).
- Internal checks (incident-internal-checks.txt): from the proxy's network namespace `delivery-api:8000/readyz` → ready; `delivery-api:8001` → connection refused. Inside the API → ready. `pg_isready` → accepting connections.
- Hypotheses:
  1. **Proxy upstream points at the wrong port** — supported: DNS resolved the right container IP (172.21.0.2) but port 8001 refuses, while 8000 on the same IP answers. Config diff (proxy-diff.txt) shows `8000 → 8001`.
  2. API or database down — ruled out: API answers on 8000 from the same network and itself, postgres is accepting, `/readyz` ready.
  3. Network membership / DNS — ruled out: name resolved to the API's edge IP and port 8000 works from the proxy namespace.
- Smallest repair: one line in `nginx/nginx.conf` restored to `http://delivery-api:8000`. File now identical to known-good `c4fad30` (`git diff --exit-code` 0). An earlier `git diff --stat` still showed one changed line because the Windows Edit left a stale index entry; `git update-index --refresh` cleared it.
- Only `proxy` recreated (`--no-deps`). API and postgres container IDs were unchanged (04-repair.txt).
- After repair: `/healthz` **200**, `/readyz` ready, `/version` same SHA, `docker compose port proxy 8080` → `127.0.0.1:8081`. smoke PASS, regression PASS (item 4, TD3 marker present, same digest) (05-smoke-regression-after-repair.txt, ps-final.txt).

## Liveness vs readiness with the database down (06-readiness-vs-liveness-db-down.txt)
`docker compose stop postgres` → `/healthz` **200** (process-only), `/readyz` **503 not_ready**. After `start postgres` both return 200 and smoke passes. The API was not restarted, because liveness never depended on PostgreSQL.

## Not tested
Blind diagnosis of an unknown fault (PENDING partner), resource-limit exhaustion, and host reboot (restart policy).
