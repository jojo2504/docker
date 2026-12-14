# Raphaël's Docker labs (TD01–TD06)

One folder per lab. In each folder:

- `README.md`: the lab report — what I did, the key commands, results, problems met and limitations, with screenshots
- `screenshots/`: terminal captures referenced by the report
- `code/`: the lab's files frozen at the commit that closed the lab
- `evidence/`: raw command outputs, with an `OBSERVATIONS.md` summary and a `SHA256SUMS` file

| TD | Folder | Frozen at commit |
|---|---|---|
| TD01: NGINX container, lifecycle, loopback only | [TD01-nginx](TD01-nginx/) | `e478de8` |
| TD02: API image (multi-stage, hash-locked, non-root), GHCR digest | [TD02-api-image](TD02-api-image/) | `ef6507b` |
| TD03: PostgreSQL, file secret, persistence, checked backup/restore | [TD03-postgresql](TD03-postgresql/) | `91c1f77` |
| TD04: Compose stack and a 502 incident | [TD04-compose](TD04-compose/) | `c4fad30` |
| TD05: SBOM, vulnerability triage, runtime hardening | [TD05-sbom](TD05-sbom/) | `49f1e22` |
| TD06: CI release by digest, deploy and rollback | [TD06-publish-rollback](TD06-publish-rollback/) | `16c036e` |

Notes:

- The labs were done in my own private repository (`Torrk963/docker-delivery`). Links to it, its CI run and its GHCR package need access to that repository.
- Each lab builds on the previous one, so the commands were run from the root of that project, not from these `code/` folders.
- On my laptop an Oracle listener owned port 8080, so the lab evidence uses `127.0.0.1:8081` for the proxy. The container side stays 8080.
- `evidence/` files are raw captures: they mention the original paths (`evidence/TD0x/`, `scripts/…`).
- No password, token or key is in this folder: the database password lives only in a Docker volume and in my local home directory.
- TD06 workflow is stored as `TD06-publish-rollback/code/container-delivery.yml` (not under `.github/`, so it does not run in this repository).
