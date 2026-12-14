# TD04 - Compose

Goal: put proxy → API → PostgreSQL in a single `compose.yaml`, keeping the data and the secret from TD03. Then break the proxy, diagnose the outage and fix it.

```
127.0.0.1:8080
   [proxy] --- edge --- [delivery-api] --- data (internal) --- [postgres]
```

## Files

- `code/compose.yaml`: 3 services, `edge` and `data` (internal) networks, `external` volumes, healthchecks, `depends_on: service_healthy`, limits
- `code/nginx/nginx.conf`: `resolver 127.0.0.11` + `proxy_pass` through a variable, timeouts, `/nginx-health`
- `code/scripts/smoke.sh` (supplied): `/healthz`, `/readyz`, `/version`
- `code/scripts/regression.sh`: identity, isolation, TD03 markers, persistence after recreating the API

## Commands

Run from the project root (with the app, the `Dockerfile` and the scripts):

```bash
set -a; . ./release.env; set +a
docker compose -p docker-delivery config --quiet
docker compose -p docker-delivery up -d --no-build --wait --wait-timeout 120
docker compose -p docker-delivery ps
bash scripts/smoke.sh && bash scripts/regression.sh
```

## The outage (502)

It was injected on purpose by changing the API port in nginx, so the cause was known in advance. It's not a real blind diagnosis.

```bash
sed -i 's/delivery-api:8000;/delivery-api:8001;/' nginx/nginx.conf
docker compose -p docker-delivery up -d --no-build --no-deps --force-recreate proxy
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/healthz   # 502
```

Keep the logs **before** touching anything, then test each hop:

| hypothesis | result | why |
|---|---|---|
| wrong port in the proxy | yes | the nginx log shows `:8001`, `wget delivery-api:8000` from the proxy works |
| API or DB down | no | `/readyz` OK from inside, `pg_isready` OK |
| DNS / network | no | the IP resolves and we get *Connection refused*, not a timeout or "host not found" |

Fix: put `8000` back and recreate **only** the proxy. Smoke and regression pass again.

## What I learned

- the service name is the DNS name, even when the IP changes after a recreate
- the API healthcheck uses `/readyz`, so "healthy" also means the database is reachable
- with `external: true`, `docker compose down -v` doesn't delete the volumes
- without the `resolver`, nginx resolves the name only once at startup and keeps a dead IP after the API is recreated
- a 502 is a symptom: nginx is fine, it's what's behind it that doesn't answer

Error I hit: `pids_limit` and `deploy.resources.limits.pids` together are rejected, so I kept the second one.
