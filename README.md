# Docker — DevOps Foundations (ESILV 2026-2027)

Repo for the Docker course. Two parts:

- [`jonathan-td/`](jonathan-td/): the 6 labs (TD), each with its code at the end of the lab and the command outputs (`evidence/`)
- [`Raphaël-td/`](Raphaël-td/): the 6 labs (TD)
- [`usecase/`](usecase/): the final project, presented as a payment order ledger that follows the TD06 architecture

## Labs

| TD                                         | Topic                                              |
| ------------------------------------------ | -------------------------------------------------- |
| [TD01](jonathan-td/TD01-nginx/)            | nginx container pinned by digest, lifecycle        |
| [TD02](jonathan-td/TD02-api-image/)        | multi-stage non-root image, publishing to GHCR     |
| [TD03](jonathan-td/TD03-postgresql/)       | PostgreSQL, private network, secret, backup/restore |
| [TD04](jonathan-td/TD04-compose/)          | everything in Compose + diagnosing a 502           |
| [TD05](jonathan-td/TD05-sbom/)             | hardening, SBOM, Trivy scan, triage                |
| [TD06](jonathan-td/TD06-publish-rollback/) | CI, release by digest, deployment, rollback        |

## Contribution

TD01, TD02, TD03 and TD06, the project decisions and the release approval were done by me. TD04 and TD05 were done by me with the help of an AI assistant (details in [`usecase/CONTRIBUTION.md`](usecase/CONTRIBUTION.md)).

Participation: speaker at Lab 1 on November 3, 2026 (+1 point). Jonathan Tran
