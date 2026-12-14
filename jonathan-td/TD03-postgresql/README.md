# TD03 - PostgreSQL

Goal: connect the API (image P) to PostgreSQL and show 4 things:

1. nothing is reachable from the host
2. the password is a protected file, not an env variable
3. data survives when the containers are **replaced**
4. the backup really works: it gets restored into another database

## Files

- `code/scripts/bootstrap.sh`: creates the `td03-private` network and the `docker-delivery_pgdata` and `docker-delivery_course-secret` volumes, generates the password and puts it in the volume as `70:20001`, mode `0440`
- `code/scripts/td03-run.sh`: starts `postgres` then `delivery-api` on the private network, with no published port
- `code/scripts/backup.sh`: `pg_dump -Fc` + `pg_restore --list` + sha256 file
- `code/scripts/restore.sh`: checks the checksum, restores into a throwaway database (`--network none`), compares the rows, then deletes the throwaway database
- `code/db/init/001-schema.sql`: `items` table

## Re-run

From `code/` (the folder has its own `course-env.sh` and `versions.env`). Careful, it uses the `docker-delivery_*` volumes, so stop any running Compose stack first:

```bash
bash scripts/bootstrap.sh
bash scripts/td03-run.sh

# no published port
docker inspect -f '{{json .HostConfig.PortBindings}}' delivery-api   # {}
curl -s -m 3 http://127.0.0.1:8080/readyz || echo "not reachable"

# but reachable from the private network
. scripts/course-env.sh
docker run --rm --network td03-private "$CURL_IMAGE" -s http://delivery-api:8000/readyz

bash scripts/backup.sh td03
bash scripts/restore.sh backups/td03.dump ../evidence/source-rows.txt
```

For persistence, I inserted two marker rows, one with SQL and one through the API. Then I did `stop` + `rm` on both containers and ran `td03-run.sh` again, and the rows were still there. A plain `restart` wouldn't prove anything because it keeps the writable layer.

Secret permissions: UID 70 (postgres) can read it, and so can 10001 with `--group-add 20001`. 10001 without the group can't, and neither can nobody.

## What I learned

- a user-defined bridge network has DNS (`postgres` resolves), the default bridge doesn't
- `EXPOSE` is only documentation, `-p` is what opens a port
- the writable layer dies with the container, the volume stays
- env variables leak (`docker inspect`, logs), so the secret goes through a file

## Problem: `relation "items" does not exist`

`001-schema.sql` was `0600`, so postgres (UID 70) couldn't read it during init. On the next start the volume wasn't empty anymore, and init scripts only run on an empty volume. Fix: `chmod 0644`, then delete and recreate the volume (it was empty and had our labels). The traces are in `evidence/attempt1-no-schema/`.

Another trap: use `pg_isready -h 127.0.0.1` (TCP), because the temporary init server answers on the socket too early.

## Limits

The backup is on the same disk as the database. The test only covers the rows that existed when the dump was taken.
