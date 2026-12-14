candidate=ghcr.io/torrk963/docker-delivery/delivery-api@sha256:3c5f4e37549bfe6cb4500fa68877661c93b5f14aee53dcbfb69db6cf240f5e17
source_sha=16c036e4e5e74451746d580b8dfd95bf485031d5
run_url=https://github.com/Torrk963/docker-delivery/actions/runs/46932599411
previous=ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503beb2e6b8b2b4a29ad889b2997ad42db61f7ff6c7d317daa368668a2ded
reviewer=Torrk963 (human repository owner; deployment executed by Claude Code agent on the owner's laptop)
decided_at_utc=2026-12-02T17:18:21Z
decision=APPROVED
scan_disposition=0 fixed CRITICAL; 5 fixed HIGH (CVE-2026-103111, CVE-2026-109518, CVE-2026-124851, CVE-2026-84782, CVE-2026-85091) all in Debian base OS packages, identical to P; accepted until base refresh per TD5 TRIAGE.md (review 2026-12-16)
rollback_trigger=failed smoke, /version git_sha mismatch, critical CRUD/persistence regression, or runtime contract failure
reason=Candidate fixes reachable Werkzeug CVE-2026-102598 (3.1.8->3.1.9) and was built by CI from the exact source SHA with passing validation, SBOM and checksummed artifact

Limitation: the reviewer is the same person who owns the project; independence is weaker than a separate team member.
