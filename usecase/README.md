# Use case: payment order ledger

## The idea

A small neobank has a back office that records accepted payment orders. We kept the course API as is:

- an `item` = a payment order
- `name` = the order reference (`PO-2026-000123`)
- PostgreSQL = the ledger

Example call:

```bash
curl -s -X POST -H 'Content-Type: application/json' \
  -d '{"name":"PO-2026-000124"}' http://127.0.0.1:8080/api/items     # 201, order recorded
curl -s http://127.0.0.1:8080/api/items/1
```

The data is fake: no IBANs, no names, no amounts. The point isn't the app code, it's how the app is delivered and operated. A bank needs to know which code processed an order, never lose one, and be able to pull a bad version without touching the ledger.

## The TD06 architecture

```
                 GitHub Actions (workflow in jonathan-td/TD06-publish-rollback/code/)
  commit ──► validate ──► publish ──► supply-chain-release
             tests, lint   image tagged    SBOM + Trivy scan
             policy        by Git SHA      on the exact digest
                                │
                                ▼
                    ghcr.io/.../delivery-api@sha256:...   (candidate D)
                                │  approved by a reviewer
                                ▼
  host: scripts/deploy.sh <digest>      (pull, never rebuild)
                                │  if a test fails
                                ▼
         scripts/rollback.sh  ──► back to the previous image P

  running stack (compose.yaml):
  127.0.0.1:8080 ─► [proxy nginx, UID 101] ─edge─► [delivery-api, UID 10001] ─data (internal)─► [postgres, UID 70]
                                                                                                     │
                                                                                          volume docker-delivery_pgdata
```

## What each piece gives the ledger

| TD06 / stack | for the payment ledger |
|---|---|
| image identified by digest + Git SHA, visible on `/version` | we know which code processed an order (audit) |
| D approved explicitly before deployment (`APPROVAL.md`) | release decision is traced; a real bank would add the four-eyes principle |
| `deploy.sh` only recreates the API, volumes stay | no order lost during a deployment |
| `rollback.sh` puts P back | a bad release is pulled without touching the data |
| rollback doesn't rewind the database | the ledger is append-only, migrations must stay backward compatible |
| `/readyz` returns 503 without a database | the API refuses an order instead of accepting it and losing it |
| backup + tested restore | an accidental deletion can be recovered |
| database on an `internal` network, only the proxy published on 127.0.0.1 | payment data is isolated |
| password in a read-only file, not an env variable | credential management |
| non-root, read-only, `cap_drop: ALL` | if the API is compromised, the attacker can do almost nothing |
| SBOM + scan + dated exceptions (`.trivyignore.yaml`) | third-party dependencies are under control |

We used DORA (the EU Digital Operational Resilience Act) as a frame of reference, without claiming compliance.

## Visual

`visuel/ledger-stack-3d.html`: the 3D view of the stack we showed in the presentation. Open it in a browser, it's a simulation.

## Limits

- Docker runs rootful: the `docker` group equals root on the machine
- the backup is on the same disk as the database
- an image rollback doesn't restore data
- the same person approved and deployed D: no separation of duties (four-eyes principle not applied)
