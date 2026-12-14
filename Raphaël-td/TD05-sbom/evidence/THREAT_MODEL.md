# TD5 — Threat model (docker-delivery, My Laptop)

Artifact under review: `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded` (image-under-review.txt, 2026-12-02T17:03Z).
Host observations: Docker Desktop 4.49.0 / Engine 28.5.1 on Windows 11 + WSL2. The WSL user `rapha` is in the `docker` group. Other unrelated stacks (Supabase, Redis) run on the same daemon and publish on `0.0.0.0`. Windows port 8080 is held by an Oracle listener, so the proxy uses 8081.

| Asset | Attacker path | Likely abuse | Control | Test that could disprove the claim |
|---|---|---|---|---|
| Docker daemon | Any process running as a `docker`-group user, or a container with `/var/run/docker.sock` | Root-equivalent: start a privileged container, mount host FS | No socket mount in any service; no `privileged`, host PID/NET/IPC; Trivy reads an exported tar, not the socket | `verify_runtime_contract.sh` checks `docker.sock`, `Privileged`, host namespaces for every service; fails if any appears (contract-hardened.txt) |
| Database network | Another container/host process connecting to 5432 | Brute-force or dump data | No host binding; `data` network `internal: true`; only the API joins it | contract: postgres `PortBindings={}`, only on `docker-delivery_data`, `Internal=true`; regression isolation check |
| Password file | Read from env, image history, evidence, Git, or by any container user | Database takeover | File in a Docker volume, mode 0440 `70:20001`, mounted read-only; only postgres (UID 70) and API (group 20001) can read; never in env/YAML/image | bootstrap negative test (UID 10001 without 20001 cannot read); contract "no POSTGRES_PASSWORD value in env"; evidence-leak-check.txt |
| API filesystem | RCE in Flask/Werkzeug/psycopg | Persist a backdoor in `/app`, tamper code | API runs UID 10001, `read_only: true`, only `/tmp` tmpfs writable, `cap_drop: ALL`, `no-new-privileges` | root-write-denied.txt: even `--user 0` gets `Read-only file system`, exit 1; CapEff 0 |
| Proxy filesystem | Nginx exploit | Rewrite config, serve malicious content | UID 101, read-only root, `/tmp` tmpfs, caps dropped, config bind `:ro` | proxy-identity.txt CapEff 0 / NoNewPrivs 1; contract checks |
| Image identity | Mutable tag swapped in the registry, or a local rebuild | Run unreviewed code | Compose requires `DELIVERY_API_IMAGE` from release.env (GHCR `@sha256`); regression fails if running image ≠ expected digest or `/version` ≠ OCI revision | regression step 3/5; TD6 deploy rejects mutable tags |
| Runtime dependency: Werkzeug 3.1.8 (request parsing) | Crafted HTTP request through the proxy | DoS / parsing bug (CVE-2026-102598, MEDIUM, fix 3.1.9) | Body limit 16 KiB (Flask + nginx `client_max_body_size 16k`), proxy timeouts, pids/mem limits | Scan after any lock update; triage row in TRIAGE.md |

Non-assessed example: the course reference page `reading/student_support/REFERENCES.html` — owner: me, review date 2027-01-15, test: open the link and confirm it still resolves.

## Tradeoffs
- **PostgreSQL as UID 70 with read-only root** instead of the default root entrypoint + gosu. This removes every capability (CapEff 0), but a brand-new data volume must first be chowned to 70 by `bootstrap.sh`. The writable data volume is the documented exception.
- **Volume-file secret instead of Compose `secrets:` from a host file.** On Docker Desktop a file secret is a bind mount from `/mnt/c`, where POSIX modes are not enforced (observed `777`). A Docker-owned volume keeps `0440 70:20001`.
- **The daemon remains root-equivalent.** Rootless Docker was not tested. Anyone in the `docker` group still controls everything; this is residual risk.
