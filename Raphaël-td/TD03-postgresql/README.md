# TD3: Private network, persistent data, backup and restore

**Date:** 2026-12-02 16:52–16:57 UTC · **Host:** Docker Engine 28.5.1, WSL2 · **Commit:** `91c1f77`
**API image:** `…/delivery-api@sha256:6bb503be…2ded` (from TD2) · **DB:** `postgres:16-alpine@sha256:1a66d744…4551`

## Goal

Connect the API to PostgreSQL by service name on a private network, with **no host ports**. Keep the data in a named volume. Prove recovery with an independent backup and a clean restore.

## What I built

| Script | Role |
|---|---|
| `scripts/bootstrap.sh` | Creates labelled volumes `docker-delivery_pgdata` and `docker-delivery_course-secret`, plus network `td03-private` |
| `scripts/td03-run.sh` | Starts `postgres` and `delivery-api` on `td03-private`, with no `--publish` |
| `scripts/backup.sh NAME` | `pg_dump` custom format → `backups/NAME.dump`, validated with `pg_restore --list`, plus a `.sha256` sidecar |
| `scripts/restore.sh DUMP` | Verifies the checksum, then restores into a **separate disposable** container + new volume with `--network none` |

### Secret handling

- 32-byte random password generated into `~/.config/docker-delivery/secrets/` in WSL (mode 0600). It is not in the repo, because `/mnt/c` ignores `chmod`.
- Copied into the secret volume through **stdin** (never an argument, env var or image layer) as `/run/secrets/postgres_password.txt`, owner `70:20001`, mode `0440`.
- Both containers mount the volume **read-only** and only get `POSTGRES_PASSWORD_FILE=...`.
- Readability: postgres (UID 70) can read it; API UID 10001 with group 20001 can read it; UID 10001 **without** the group **cannot** (negative test passes).

## Claims and results

| Claim | Proof | Result |
|---|---|---|
| Private reachability | Only `delivery-api` and `postgres` are on `td03-private`; `postgres` resolves instantly to 172.20.0.2; peer curl `delivery-api:8000/readyz` → 200 ready; `PortBindings={}` for both | PASS |
| Persistence | Wrote SQL row `td03-sql-marker` and API item id=2, **removed both containers**, recreated them from the script: **new container IDs**, same rows | PASS |
| Backup | `backups/td03.dump` (2749 B), `pg_restore --list` shows table `items`, sha256 `1be5bd3e…bfe` | PASS |
| Restore | Checksum OK → disposable container (`--network none`), restored in **67 ms**, both markers present; working DB untouched (same ID/StartedAt) | PASS |
| Negative | Tampered copy (+1 byte) → checksum FAILED, exit 2, nothing created | PASS |
| Leak check | Password bytes not found in `evidence/` or `.git/` | PASS |

**Why new container IDs matter:** a plain restart keeps the same writable layer, so it proves nothing. New IDs prove the containers are new objects, and the data survived only because it lives in the named volume.

## Problems and fixes

- The first run exited 2: my wait loop hid the peer container's errors, and the curl image was being pulled silently. Fix: pre-pull the pinned curl image and print the last error. The replay passed first time.

## Evidence

`evidence/TD03/`: `01-bootstrap.txt`, `02a-run-peer-check-hidden-error.txt`, `02b-run.txt`, `03-private-reachability.txt`, `04-persistence.txt`, `05-backup-restore.txt`, `06-negative-and-leak-check.txt`, `markers.env`, `SHA256SUMS`

## Limitations

- A backup only covers what existed when it was taken; no RPO/RTO target was demonstrated.
- `backups/` is on `/mnt/c`, so its file permissions are not enforced. It is git-ignored.
- If both the WSL password copy and the volume were lost, the DB password would have to be reset.

## Screenshots

![no published ports for postgres and api](screenshots/TD03-no-ports.png)
![backup + restore output with checksum OK](screenshots/TD03-backup-restore.png)
