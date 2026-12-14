# TD05 threat model — delivery stack (proxy -> delivery-api -> postgres)

Scope: one rootful Docker Engine 29.9.0 on my laptop (Arch Linux, cgroup v2, seccomp
builtin profile). Image under review: see `image-under-review.txt`.
Host observations (`host-observations.txt`, before hardening): only `127.0.0.1:8080`
listens; `/var/run/docker.sock` is `root:docker 0660` and my user is in group `docker`;
all three containers had a writable root, no capability drop and no `no-new-privileges`.

Trust boundaries: (1) host loopback -> proxy, (2) proxy -> API on `edge`,
(3) API -> postgres on `data` (internal), (4) Docker daemon <-> everything,
(5) registry/CI -> image on this host.

| # | Asset | Attacker path | Likely abuse | Control | Test that could disprove the claim |
|---|---|---|---|---|---|
| 1 | Docker daemon (root-equivalent) | Any process that can reach `/var/run/docker.sock` (my `docker` group membership, or a container that mounts the socket) | Start a `--privileged` container mounting `/`, i.e. root on the host | No container mounts the socket; Trivy reads an exported tar, not the socket; no `privileged`, no host namespaces | `verify_runtime_contract.sh` fails if any container mount source is `docker.sock` or `Privileged=true`/host network; grep compose for `docker.sock` |
| 2 | Database network | A compromised proxy, or a host/LAN client, tries to reach 5432 | Brute-force or use stolen password, dump data | postgres only on `data` (internal: true), proxy not on `data`, no host port | `docker inspect` PortBindings `{}` for postgres; `docker exec proxy nc -z postgres 5432` must fail (name not resolvable from `edge`) |
| 3 | Password file | Read from image layers, env, logs, evidence, or by an unrelated process in a container | Log in to postgres | File in a Docker volume, `70:20001 0440`, mounted read-only; only postgres (UID 70) and the API (group 20001) can read; only `*_FILE` env var holds a path | `test -r` as API passes; as UID 10001 without group 20001 fails (TD03); evidence leak scan (Step 4) finds no match; `docker inspect .Config.Env` shows only the path |
| 4 | API / proxy filesystem | RCE in Flask/Gunicorn or nginx | Drop a web shell, modify code/config, persist across requests | `read_only: true` roots, writable only `tmpfs /tmp` (noexec, nosuid, size-bounded), code root-owned, process UID 10001/101, `cap_drop: ALL`, `no-new-privileges` | `docker exec --user 0 api touch /app/x` must fail with "Read-only file system"; `CapEff: 0000000000000000`, `NoNewPrivs: 1` |
| 5 | Image identity | Tag moved / registry tampering / build from unknown source | Run code that was never tested or scanned | Deploy only `ghcr.io/...@sha256:` coordinates; OCI revision label = Git SHA = `/version.git_sha`; scan bound to the same digest | `regression.sh` fails if running image != release.env digest or `/version` SHA != OCI label; `scanned-digest.txt` must equal running `.Config.Image` |
| 6 | Runtime dependency (psycopg-binary 3.2.9 bundling libpq/OpenSSL; Flask/Werkzeug) | Malicious or vulnerable package, or a CVE reachable by HTTP requests | RCE / request smuggling / TLS issues on the DB link | Hash-locked `requirements.txt` (`--require-hashes`, wheels only), SBOM + scan per digest, triage with owner and review date | SBOM lists exact versions; Trivy JSON for the digest; rebuild with a changed hash must fail the pip install |
| 7 | Availability | Request flood or fork bomb inside a container | Exhaust host memory/PIDs | CPU, memory and pids limits per service; nginx 16k body limit and timeouts | `docker inspect` shows Memory/NanoCpus/PidsLimit set; `verify_runtime_contract.sh` fails if 0 |

Non-assessed example from the brief: a public documentation page should have an owner
and a review date; the test is that its link still resolves.

## Tradeoffs (justified)

- **PostgreSQL keeps a writable named volume.** A database must write its data directory;
  read-only root is applied but `/var/lib/postgresql/data` (volume) and the socket dir
  `/var/run/postgresql` + `/tmp` (tmpfs) stay writable. Runtime exception documented in compose.
- **PostgreSQL runs directly as `70:70` instead of root + `su-exec`.** This lets it drop ALL
  capabilities, but the entrypoint can no longer `chown` a brand-new data volume. Cost: a
  fresh volume must be prepared with UID 70 ownership first (our volume already is).
- **Rootful Docker stays.** Rootless Docker or user-namespace remapping would shrink row 1,
  but changes volume ownership and networking for the whole course. Residual risk: anyone in
  group `docker` on this laptop is effectively root.
- **API container health uses Python, not curl**: no extra binaries in the image, smaller attack
  surface; the health probe itself runs as UID 10001.
