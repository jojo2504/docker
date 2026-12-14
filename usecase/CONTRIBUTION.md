# Contribution and AI-assistance disclosure

Team: jojo2504 (repository owner).

| Work                                                                                                   | Performed by            |
| ------------------------------------------------------------------------------------------------------ | ----------------------- |
| TD01: pinned NGINX run script, lifecycle observations, evidence                                        | jojo2504                |
| TD02: multi-stage non-root image, GHCR publication, evidence                                           | jojo2504                |
| TD03: PostgreSQL, private network, secret, backup/restore, evidence                                    | jojo2504                |
| TD04: Compose stack, 502 incident reproduction, runbook, evidence                                      | jojo2504 with AI's help |
| TD05: hardening, SBOM, Trivy scan, triage, evidence                                                    | jojo2504 with AI's help |
| TD06: CI workflow, release by digest, deployment, rollback, evidence                                   | jojo2504                |
| Project decisions: private repository, GHCR publication, tool installation (buildx), token scopes      | jojo2504                |
| TD06 release review and approval of candidate D (`jonathan-td/TD06-publish-rollback/code/APPROVAL.md`) | jojo2504                |

## How the AI assistance was used

- AI assistance was used only in TD04 and TD05.
- The TD04 incident was injected on purpose, so its cause was known in advance. It is reported as
  a reproduction, not as a blind diagnosis.
- In TD06 the owner both deployed and approved, so there was no separation of duties.
