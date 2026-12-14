# TD5 — Vulnerability triage

Scan: Trivy 0.73.0 (`aquasec/trivy:0.73.0@sha256:4bbf3824…07f`), DB downloaded fresh 2026-12-02T17:04:44Z–17:05:23Z from `mirror.gcr.io/aquasec/trivy-db:2` (trivy-vuln-stderr.txt), report CreatedAt 2026-12-02T17:05:25Z.
Image: `ghcr.io/torrk963/docker-delivery/delivery-api@sha256:6bb503be…2ded` (Debian 13.7 base `python:3.12-slim@sha256:44ff437b…ec9b`).
Observed totals (vulnerabilities.json): **CRITICAL 0, HIGH 61, MEDIUM 151, LOW 97, UNKNOWN 12**. SBOM: CycloneDX, 102 components.

All 61 HIGH findings are Debian OS packages of the pinned base. 51 have no fixed version (status `affected` / `fix_deferred`). 10 package rows have a Debian fix: openssl family CVE-2026-84782, libpcre2 CVE-2026-103111, apt/libapt-pkg CVE-2026-109518, libzstd1 CVE-2026-124851, zlib1g CVE-2026-85091. No HIGH is in the Python dependency graph.

| Finding | Component / version | Fix | Reached by this workload? | Attacker path | Disposition | Owner | Review | Residual risk |
|---|---|---|---|---|---|---|---|---|
| CVE-2026-84782 (HIGH) | libssl3t64 / openssl 3.5.7-1~deb13u2 | 3.5.7-1~deb13u3 | Partly: Python `hashlib`/`ssl` link the system libcrypto. The API serves plain HTTP behind the proxy and opens no TLS. psycopg-binary ships its own libpq/OpenSSL. | Would need code reaching the affected OpenSSL routine; no TLS endpoint exposed | **Rebuild** on a newer instructor-approved `python:3.12-slim` digest that includes deb13u3, rescan, rerun smoke/regression, publish a new digest via TD6 | Raphael (team) | 2026-12-16 | Until the rebuild, the low-reachability OpenSSL bug stays in the image |
| CVE-2026-85091 (HIGH) | zlib1g 1.3.1-1+b1 | 1.3.1-1+deb13u1 | Possibly: Python `zlib`/gzip; the app does not decompress client input | Crafted compressed data — no such input path in the API | Rebuild with the same base refresh as above | Raphael | 2026-12-16 | Low |
| CVE-2026-109518 (HIGH) | apt 3.0.3 | 3.0.4 | No: apt is never run at runtime, and the root FS is read-only with no root process | Requires running apt as root inside the container | Time-bounded accept until base refresh; long-term: distroless/minimal runtime without apt | Raphael | 2026-12-16 | Negligible at runtime |
| CVE-2026-76642 / 78408–78410 (HIGH, no fix) | util-linux family 2.41.5 | none | No: `mount`, `login`, `util-linux` binaries are not invoked; CapEff 0 + no-new-privileges block mount/setuid abuse | Local attacker after RCE trying setuid/mount tools | Time-bounded **accept** (no fix exists); mitigated by cap_drop ALL, no-new-privileges, read-only root | Raphael | 2027-01-15 | Present until Debian ships a fix |
| CVE-2026-102598 (MEDIUM) | Werkzeug 3.1.8 | 3.1.9 | **Yes**: request parsing path of every API call | Crafted HTTP request through proxy | **Rebuild**: regenerate `requirements.txt` with pip-tools (Werkzeug 3.1.9, hashes), unit tests, new image, rescan, promote through TD6. Interim mitigation: 16 KiB body limit at nginx and Flask, proxy timeouts | Raphael | 2026-12-16 | DoS of API workers until rebuilt; PID/memory limits bound blast radius |

Decision rule applied: a reachable package with a fix → rebuild on a fixed pinned input, scan the **new** digest, retest before promotion. No fix and unreachable under this architecture → dated, evidence-backed exception. No finding was hidden or filtered from `vulnerabilities.json`.

These rebuilds were **not executed in TD5**. They produce a new digest that needs its own scan and approval (TD6 path).
