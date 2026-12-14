# Predictions written before each lifecycle change (UTC times in 04-lifecycle.txt)
1. stop: container ID unchanged; ps -a shows Exited; HTTP fails (connection refused, code 000); image still present.
2. start: same container ID as original; ps -a shows Up; HTTP 200; image present.
3. stop + rm (labelled TD01 object only): container gone from ps -a; HTTP fails; image still present locally.
4. recreate with scripts/td01-run.sh: NEW container ID (different from original); Up; HTTP 200; same pinned image.
