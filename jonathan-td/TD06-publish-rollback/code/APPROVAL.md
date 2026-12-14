candidate=ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:3507d39bdbfcbb2c556029d7bd12ef0dacac3f305c0111adf4b6bdc7ce66f391
source_sha=adac0e343f2fee69782496774d6ad69177e9463a
run_url=https://github.com/jojo2504/docker-workshops/actions/runs/46933444979
previous=ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8
reviewer=jojo2504
decided_at_utc=2026-12-02T17:32:23Z
decision=APPROVED
scan_disposition=0 CRITICAL; 5 fixed HIGH Debian base CVEs (CVE-2026-103111, CVE-2026-109518, CVE-2026-124851, CVE-2026-84782, CVE-2026-85091) accepted until 2026-12-16 per evidence/TD05/TRIAGE.md; CI gate exit 0
rollback_trigger=failed smoke, /version git_sha mismatch, critical CRUD/persistence regression, or runtime contract failure
reason=CI run for the exact source SHA succeeded, artifact checksums verified, digest and OCI revision match the release SHA, scan findings within the dated exceptions

Note: I (jojo2504, repository owner) approved interactively and also deployed.
