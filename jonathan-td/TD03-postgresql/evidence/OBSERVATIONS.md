# TD03 observations

Host: My Laptop, Docker Engine 29.9.0. I ran it on 2026-12-02 (UTC in files).
API image: `ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8` (from release.env).
Database image: `postgres:16-alpine@sha256:1a66d744…4551` (PostgreSQL 16.15).

## Resources and secret (bootstrap.txt, bootstrap-2.txt, secret-readability.txt)

- `scripts/bootstrap.sh` created bridge network `td03-private` and volumes
  `docker-delivery_pgdata` and `docker-delivery_course-secret`, all labelled
  `course.lab=TD03`, `course.environment=course-lab`. On re-run it reuses an object
  only if it carries `course.environment=course-lab`, otherwise it stops.
- Password: 32 random bytes, base64url (43 chars), written to ignored
  `secrets/postgres_password.txt` (mode 600). It was never printed. It is copied by a
  `--network none` helper into the secret volume as `/run/secrets/postgres_password.txt`,
  owner `70:20001` (postgres UID : shared secret group), mode `0440`; directory `root:20001 0751`.
- Readability checks as each identity: UID 70 readable; UID 10001 with
  `--group-add 20001` readable; UID 10001 without the group NOT readable; nobody NOT readable.

## Private reachability (private-reachability.txt)

- `postgres` and `delivery-api` are the only members of `td03-private`
  (172.19.0.2 and .3). From a temporary curl peer on that network:
  `GET http://delivery-api:8000/readyz` -> 200 `{"status":"ready","dependency":"postgres"}`;
  `nslookup postgres` -> 172.19.0.2 (Docker embedded DNS by service/container name).
- `HostConfig.PortBindings` is `{}` for both; `NetworkSettings.Ports` shows
  `5432/tcp: null` and `8000/tcp: null` (exposed, not published). A host
  `curl 127.0.0.1:8080` failed with exit 7: nothing is reachable from the host.
- Limits: postgres 512 MiB / 1.0 CPU / 200 pids; API 256 MiB / 0.5 CPU / 100 pids.

## First attempt failed: schema not applied (attempt1-no-schema/)

- `INSERT` failed with `relation "items" does not exist`; `POST /api/items` returned 500.
- Cause: the bind-mounted `db/init/001-schema.sql` was mode 0600 (owned by my host
  user). The entrypoint runs init scripts as UID 70, which could not read it. The
  failed first boot still left an initialised data directory, so every later start
  printed `Database directory appears to contain a database; Skipping initialization`.
  Init scripts only run on an EMPTY data volume.
- Fix: `chmod 0644 db/init/001-schema.sql` (Git does not record this mode), removed
  only the TD03-labelled containers and the just-created, empty
  `docker-delivery_pgdata` (labels checked), re-ran bootstrap and td03-run.
  `postgres-init-log.txt` then shows `running /docker-entrypoint-initdb.d/001-schema.sql` / `CREATE TABLE`.

## Persistence (persistence-*.txt, replacement.txt)

- Markers: SQL row id 1 `td03-sql-marker`; API item id 2 `td03-api-marker` (HTTP 201).
  Precisely: before replacement postgres `7ff7878019a4…`, API `4bbbf32f392f…`;
  after replacement postgres `8876a7e3d90a…`, API `be255a8fa498…`.
- Both containers were stopped and removed (label checked); `docker volume ls` still
  listed both named volumes. After `scripts/td03-run.sh` the same two rows came back
  byte-identical (same ids, names and microsecond timestamps) and `/readyz` was 200.
- Why this proves persistence: the new container IDs show these are new container
  objects with fresh writable layers, so the rows can only have come from the named
  volume. A `docker restart` would keep the same container and its writable layer, so it
  would not separate "data in the volume" from "data in the container".

## Backup and recovery (backup.txt, restore.txt)

- `scripts/backup.sh td03`: `pg_dump --format=custom`, 2735 bytes, nonempty,
  `pg_restore --list` shows TABLE `items`, SEQUENCE and TABLE DATA entries,
  SHA-256 `d4ba293bf21fa7bf265d5e08e459e8280ae4bb9910e775ca81dd3491e8cbee2f`.
- `scripts/restore.sh`: checksum verified (`td03.dump: OK`) before restore, into a separate
  container `restore-check` with a new volume `restore-check-data`, `network=none`,
  no ports. `pg_restore` took 0.12 s. Restored rows equal `source-rows.txt` exactly
  (`PASS`). The working postgres kept the same ID and StartedAt and the same rows.
  Only then were the labelled disposable container and volume removed.
- Limit: this proves recovery of the rows captured at 17:09:46Z only — not writes after
  the dump, not loss of the host disk (the dump sits on the same machine), and not a
  defined RPO/RTO.

## Not in Git

`secrets/` and `backups/` are git-ignored; a grep of the repository for the password
value found no match.
