# My Docker labs

One folder per lab. In each folder:

- `README.md`: what I did, the important commands and the problems I ran into
- `code/`: the files as they were at the end of the lab (frozen copy)
- `evidence/`: raw command outputs, with an `OBSERVATIONS.md` summary

Each lab builds on the previous one. The app code isn't in this repo: the TD02, TD04, TD05 and TD06 commands were run from the root of the project at the time. TD01 and TD03 can be re-run from their own `code/` folder.

| TD | Folder |
|---|---|
| TD01: nginx and container lifecycle | [TD01-nginx](TD01-nginx/) |
| TD02: API image, GHCR publishing | [TD02-api-image](TD02-api-image/) |
| TD03: PostgreSQL, secret, backup | [TD03-postgresql](TD03-postgresql/) |
| TD04: Compose and a 502 outage | [TD04-compose](TD04-compose/) |
| TD05: hardening and SBOM | [TD05-sbom](TD05-sbom/) |
| TD06: CI, deployment and rollback | [TD06-publish-rollback](TD06-publish-rollback/) |

Note: the files in `evidence/` are raw captures. They still mention the old paths (`project_starter/`, `evidence/TD0x/`) because the repo was reorganized afterwards.
