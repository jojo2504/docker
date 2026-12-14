# TD04 observations

Host: My Laptop, Docker Engine 29.9.0, Compose 5.6.0.

## Compose model

- `compose.yaml` (project `docker-delivery`): `proxy` -> `delivery-api` -> `postgres`.
  Networks: `edge` (proxy, API) and `data` (API, postgres, `internal: true`, no outside route).
  Only `proxy` publishes, on `127.0.0.1:8080` (`resolved-compose.yaml`: one `ports`
  entry, `host_ip: 127.0.0.1`). The API only `expose`s 8000; postgres exposes nothing.
- The TD03 volumes are attached as `external` (`docker-delivery_pgdata`,
  `docker-delivery_course-secret`), so `docker compose down -v` cannot delete them.
  The password stays a file in the secret volume (`/run/secrets/postgres_password.txt`,
  read-only); no value is in YAML or Git. A Compose `secrets:` file entry was not
  used: without Swarm it is a bind mount that keeps the host file's owner/mode
  (my UID, 0600), which UID 70 and UID 10001 cannot read.
- Health checks: postgres `pg_isready -h 127.0.0.1`; API = `/readyz` (readiness, overrides
  the image's liveness check); proxy = local `/nginx-health`. `depends_on: service_healthy`
  orders postgres -> API -> proxy. Restart `unless-stopped`; stop grace 30/30/10 s;
  limits postgres 1 CPU/512M/200 pids, API 0.5/256M/100, proxy 0.5/128M/100.
- Nginx: `resolver 127.0.0.11 valid=10s` and a variable `proxy_pass`, so a recreated API
  (new IP) is found again. Bounded timeouts (connect 3 s, read/send 15 s), forwarded headers.
- Migration (`pre-migration.txt`, `migration.txt`): TD03 labels checked, only the old
  `postgres`/`delivery-api` containers and `td03-private` network removed; both volumes kept.

## Known-good baseline

- Known-good definition SHA: `50093cb018378c710ba46954f41e9b09af8900e6` (`known-good-sha.txt`).
- API digest: `ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`,
  revision `41eb910e…`. `up --wait` reported all three healthy (`ps-healthy.txt`).
- `/healthz`, `/readyz`, `/version` all 200; TD03 markers id 1 and 2 readable through
  the proxy (`baseline-identity.txt`). `smoke.sh` PASS, `regression.sh` PASS (`baseline-*.txt`).

## Incident

- IMPORTANT LIMIT: no partner was available. I injected the fault myself, so
  the cause was known in advance; this is a reproduction, not a blind diagnosis
  (`incident-injection-note.txt`). Ask a partner to redo it blind if you need that credit.
- First observation: `2026-12-02T17:12:35Z`. `GET /healthz` via the proxy -> **502**,
  nginx "Bad Gateway" body (`incident-status.txt`, `incident-body.txt`).
- `incident-ps.txt`: all three containers up; API and postgres `healthy`.
- Proxy log: `connect() failed (111: Connection refused) while connecting to upstream ... upstream: "http://172.20.0.2:8001/healthz"`.
- API log: no errors, no request reached it during the failure.
- Internal checks before repair (`incident-internal-checks.txt`): `/readyz` inside the API
  container -> ready; the API listens on `0.0.0.0:8000` (hex `1F40`); `pg_isready` -> accepting;
  from the proxy container `delivery-api:8000` -> 200, `delivery-api:8001` -> connection refused;
  proxy's own `/nginx-health` -> ok; DNS resolved `delivery-api`.

Hypotheses:

1. Proxy upstream points to the wrong port (supported: log shows `:8001`, refused; same host on
   `:8000` answers; `proxy-diff.txt` shows 8000 -> 8001).
2. API or database down (ruled out: API healthy and ready from inside, `pg_isready` accepting).
3. DNS/network problem between proxy and API (ruled out: the log shows a resolved IP
   172.20.0.2 and "Connection refused", which is an answer from that host — a DNS or network
   failure would be "host not found" or a timeout; and `:8000` works from the proxy).

## Repair and replay

- Smallest repair: `nginx/nginx.conf` line 31 back to `set $api_upstream delivery-api:8000;`.
  Only `proxy` was recreated (`--no-deps --force-recreate`); API, postgres and volumes kept.
- Same request after repair: `/healthz` -> **200** (`repaired-status.txt`); `/readyz` ready;
  `/version` git_sha `41eb910e…`; proxy port `127.0.0.1:8080`.
- `smoke.sh` PASS, `regression.sh` PASS: same digest, markers 1-2 present, loopback-only
  publication, a new item survived an API container replacement (`repaired-*.txt`, `ps-final.txt`).

## Not tested

No blind diagnosis; no database failure, secret failure or host-port conflict; no load;
no proxy behaviour while the API is restarting under traffic.
