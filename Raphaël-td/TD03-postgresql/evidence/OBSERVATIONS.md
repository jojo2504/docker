# TD3 — Observations

- Host: My Laptop, Docker Engine 28.5.1 (Docker Desktop, WSL2 Ubuntu Bash). Captures 2026-12-02T16:52Z–16:57Z UTC.
- API image: `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded` (release.env, TD2).
- PostgreSQL: `postgres:16-alpine@sha256:1a66d744…4551` (PostgreSQL 16.15).
- Definitions: `scripts/bootstrap.sh`, `scripts/td03-run.sh`, `scripts/backup.sh`, `scripts/restore.sh` — commit `91c1f77`.

## Resources and secret (01-bootstrap.txt)

- Labelled (`course.lab=TD03`, `course.environment=course-lab`) volumes `docker-delivery_pgdata` and `docker-delivery_course-secret`; network `td03-private` (bridge).
- Password: 32-byte `secrets.token_urlsafe`, generated into `~/.config/docker-delivery/secrets/postgres_password.txt` on the WSL ext4 filesystem with mode **0600** (dir 0700). I did not keep it under the repo's `secrets/` because `/mnt/c` (drvfs) ignores `chmod` — a test file stayed `777`. The file is outside the Git work tree; `secrets/` is also git-ignored.
- Copied into the volume through stdin (never an argument, env var or image layer): `/run/secrets/postgres_password.txt`, owner `70:20001` (postgres UID : API secret-reader GID), mode `0440`.
- Readability tests: postgres UID 70 → readable; UID 10001 + group 20001 → readable; UID 10001 without group → **not** readable (negative check passes).
- Both services mount the volume **read-only** and receive only `POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password.txt`.

## Claim 1 — Private reachability (03-private-reachability.txt)

- Network membership: `td03-private` members = `delivery-api postgres`.
- Docker DNS: peer `nslookup postgres` → 172.20.0.2; the API resolves `postgres` → 172.20.0.2 instantly (in TD2 on the default bridge the same lookup failed after ~15 s).
- Peer `curl http://delivery-api:8000/readyz` → `200 {"dependency":"postgres","status":"ready"}`.
- Host bindings: `PortBindings={}` for both; `docker port` prints nothing. Neither service is reachable from the host.
- Limits: postgres 512 MiB / 1 CPU / 200 PIDs; API 256 MiB / 0.5 CPU / 100 PIDs; API runs `uid=10001 groups=10001,20001`.
- First run (02a) exited 2: my wait loop hid the peer container's errors, and the API logged **no** `/readyz` request in 2 minutes, so the helper never reached it (most likely the hidden pull of the curl image). A manual peer check then returned 200. Fix: pre-pull the pinned curl image and print the last error. Replay 02b passed on the first attempt.

## Claim 2 — Persistence (04-persistence.txt)

- SQL row `1|td03-sql-marker-20261202T165543Z` (psql) and API item `id=2 td03-api-marker` (POST /api/items).
- Container IDs before: postgres `d0af21db…`, api `1f0c04c6…`. Both removed after label check, volumes kept, saved definition re-run.
- After: postgres `c7f1c7c7…`, api `faf92827…` (**new IDs**); both records read back identically (`diff` empty), GET /api/items/2 returns the same item and timestamp.
- A new container ID proves these are new objects with fresh writable layers. The data survived only because it lives in the named volume. A plain restart would keep the same container and its layer, so it would prove nothing.

## Claim 3 — Recovery (05-backup-restore.txt, 06-negative-and-leak-check.txt)

- `bash scripts/backup.sh td03` → `backups/td03.dump` (2749 bytes, git-ignored), `pg_restore --list` shows table `items`, its sequence and TABLE DATA; sha256 `1be5bd3e84038ab1607420797566d14dbbfce2ce8d2274d8666843ec4659ebff`.
- `restore.sh` verified the checksum (`td03.dump: OK`), created a separate labelled container + new volume with `--network none` and no port, restored in **67 ms**, and both markers came back (`restored_items=2`). It then removed only that container and volume.
- The working postgres had the same ID and StartedAt before and after, and its rows were unchanged.
- Negative: a tampered copy (1 byte appended) was refused, `FAILED` checksum, exit 2, no target created.
- Leak check: password bytes are not present in `evidence/` or `.git/`.

## Limitations

- The backup only proves recovery of what was captured at 16:56:25Z. Later writes would be lost; no RPO/RTO objective is demonstrated.
- `backups/` is on `/mnt/c`, so its 0700/0600 modes are not enforced by the filesystem; it is git-ignored and must not be shared.
- The host password copy exists only in my WSL home; losing both it and the volume would mean resetting the database password.
