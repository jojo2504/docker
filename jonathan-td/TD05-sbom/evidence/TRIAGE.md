# TD05 triage — High/Critical findings

Scan: `vulnerabilities.json` (Trivy 0.73.0, DB downloaded fresh at 2026-12-02T17:14:50Z, report
`CreatedAt` 2026-12-02T17:15:33Z) for
`ghcr.io/jojo2504/docker-workshops/delivery-api@sha256:63c40d28387014da4fee76f8b1aa0b36232abcbeafc8269b713d6824969f6ac8`
(local image ID `sha256:956b00b7…`, Debian 13.7, Python 3.12.14).

Totals observed: **0 CRITICAL, 61 HIGH** (all OS packages), 151 MEDIUM, 97 LOW, 12 UNKNOWN.
Python packages: 11 MEDIUM, 3 LOW, no High/Critical. The 61 HIGH rows are 18 distinct CVEs,
grouped below (one CVE often hits several binary packages from the same source).

Owner for every row: jojo2504 (project owner). Review date for every accepted row: **2026-12-16**
(two weeks), or earlier if a new instructor-approved `PYTHON_IMAGE` digest is published.

| CVE | Sev | Package(s) / installed | Fix | Does this workload reach it? | Attacker path | Disposition |
|---|---|---|---|---|---|---|
| CVE-2026-109518 | HIGH | apt, libapt-pkg7.0 3.0.3 | 3.0.4 | No. apt never runs at runtime: process is UID 10001, root FS read-only, no package manager use. | needs root + apt run | REBUILD when an instructor-approved base digest ships the fix (Debian fixed `3.0.4`); until then time-bounded accept |
| CVE-2026-76642 | HIGH | bsdutils, libblkid1, liblastlog2-2, libmount1, libsmartcols1, libuuid1, login, mount, util-linux 1:2.41.5-0+deb13u1 | none (affected) | No. mount/nsenter need CAP_SYS_ADMIN; all capabilities are dropped and no-new-privileges is set. | needs caps (dropped) | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-78408 | HIGH | bsdutils, libblkid1, liblastlog2-2, libmount1, libsmartcols1, libuuid1, login, mount, util-linux 1:2.41.5-0+deb13u1 | none (affected) | No. mount/nsenter need CAP_SYS_ADMIN; all capabilities are dropped and no-new-privileges is set. | needs caps (dropped) | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-78409 | HIGH | bsdutils, libblkid1, liblastlog2-2, libmount1, libsmartcols1, libuuid1, login, mount, util-linux 1:2.41.5-0+deb13u1 | none (affected) | No. mount/nsenter need CAP_SYS_ADMIN; all capabilities are dropped and no-new-privileges is set. | needs caps (dropped) | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-78410 | HIGH | bsdutils, libblkid1, liblastlog2-2, libmount1, libsmartcols1, libuuid1, login, mount, util-linux 1:2.41.5-0+deb13u1 | none (affected) | No. mount/nsenter need CAP_SYS_ADMIN; all capabilities are dropped and no-new-privileges is set. | needs caps (dropped) | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-54369 | HIGH | libacl1 2.3.2-2+b1 | none (affected) | No. No ACL manipulation by the app; FS read-only. | local only | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2025-69720 | HIGH | libncursesw6, libtinfo6, ncurses-base, ncurses-bin 6.5+20250216-2 | none (affected) | No. Terminal UI library; Gunicorn/Flask never call it; no TTY in the container. | none from HTTP | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-103111 | HIGH | libpcre2-8-0 10.46-1~deb13u2 | 10.46-1~deb13u3 | No. Used by grep/sed-type tools; Python `re` has its own engine. Not on the request path. | local shell only | REBUILD when an instructor-approved base digest ships the fix (Debian fixed `10.46-1~deb13u3`); until then time-bounded accept |
| CVE-2026-119373 | HIGH | libsqlite3-0 3.46.1-7+deb13u2 | none (affected) | No. The app uses PostgreSQL; nothing opens SQLite/FTS5 data. | none | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-119374 | HIGH | libsqlite3-0 3.46.1-7+deb13u2 | none (affected) | No. The app uses PostgreSQL; nothing opens SQLite/FTS5 data. | none | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-119379 | HIGH | libsqlite3-0 3.46.1-7+deb13u2 | none (affected) | No. The app uses PostgreSQL; nothing opens SQLite/FTS5 data. | none | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-107494 | HIGH | libssl3t64, openssl, openssl-provider-legacy 3.5.7-1~deb13u2 | none (fix_deferred) | Partly. libssl is loaded by Python `ssl`/hashlib, but the API serves plain HTTP behind the proxy and the DB link uses psycopg-binary's own bundled libpq/OpenSSL. QUIC/DTLS code paths are never used. | none from HTTP (no QUIC/DTLS) | Time-bounded ACCEPT (Debian deferred the fix); re-scan weekly |
| CVE-2026-124709 | HIGH | libssl3t64, openssl, openssl-provider-legacy 3.5.7-1~deb13u2 | none (fix_deferred) | Partly. libssl is loaded by Python `ssl`/hashlib, but the API serves plain HTTP behind the proxy and the DB link uses psycopg-binary's own bundled libpq/OpenSSL. QUIC/DTLS code paths are never used. | none from HTTP (no QUIC/DTLS) | Time-bounded ACCEPT (Debian deferred the fix); re-scan weekly |
| CVE-2026-84782 | HIGH | libssl3t64, openssl, openssl-provider-legacy 3.5.7-1~deb13u2 | 3.5.7-1~deb13u3 | Partly. libssl is loaded by Python `ssl`/hashlib, but the API serves plain HTTP behind the proxy and the DB link uses psycopg-binary's own bundled libpq/OpenSSL. QUIC/DTLS code paths are never used. | none from HTTP (no QUIC/DTLS) | REBUILD when an instructor-approved base digest ships the fix (Debian fixed `3.5.7-1~deb13u3`); until then time-bounded accept |
| CVE-2026-16742 | HIGH | libsystemd0, libudev1 257.13-1~deb13u1 | none (affected) | No. libsystemd/libudev are linked by util-linux; no systemd-homed in a container. | none | Time-bounded ACCEPT (no fix published); re-scan weekly |
| CVE-2026-124851 | HIGH | libzstd1 1.5.7+dfsg-1 | 1.5.7+dfsg-1+deb13u1 | No. No zstd decompression in the app. | none | REBUILD when an instructor-approved base digest ships the fix (Debian fixed `1.5.7+dfsg-1+deb13u1`); until then time-bounded accept |
| CVE-2026-9538 | HIGH | perl-base 5.40.1-6+deb13u1 | none (fix_deferred) | No. perl-base is in the base OS only; Archive::Tar is never run. | none | Time-bounded ACCEPT (Debian deferred the fix); re-scan weekly |
| CVE-2026-85091 | HIGH | zlib1g 1:1.3.dfsg+really1.3.1-1+b1 | 1:1.3.dfsg+really1.3.1-1+deb13u1 | Low. Python zlib is importable, but the API never writes gzip (`gz_vacate` is on the gzwrite path); request bodies are limited to 16 KiB JSON. | theoretical | REBUILD when an instructor-approved base digest ships the fix (Debian fixed `1:1.3.dfsg+really1.3.1-1+deb13u1`); until then time-bounded accept |

## Representative decision

**CVE-2026-85091 (zlib1g, fix `1:1.3.dfsg+really1.3.1-1+deb13u1`).** A fix exists, but the
vulnerable function is on the gzip *write* path that this API never uses, and the base image
is frozen by the course manifest (only an instructor-approved digest may replace it). Decision:
time-bounded accept until 2026-12-16; when an approved base with the fixed package exists,
rebuild, get a new digest, re-scan that digest, rerun smoke/regression, then promote. If a
fixed, reachable finding appeared on the request path (e.g. in Flask/Werkzeug/psycopg), the
decision would be the opposite: rebuild immediately and block promotion until re-scanned.

## Residual risk

- Accepted rows are acceptable only because of the runtime controls verified in Step 4
  (non-root UID 10001, `cap_drop: ALL`, `no-new-privileges`, read-only root). If any control is
  removed, the util-linux / acl / apt rows must be re-triaged.
- "Not reachable" is an argument from the code and architecture, not a proof; a future code
  change that, e.g., uses sqlite or gzip would invalidate it.
- The scan only knows CVEs in its database at 17:14Z today; MEDIUM/LOW rows were not triaged.
- Rootful Docker daemon: anyone in group `docker` on the host is root; out of scope for image fixes.
