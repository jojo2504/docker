# TD01 observations

I ran these checks on the local Docker Engine.

## Lifecycle and final cleanup

These are actual observations from my run. Predictions were recorded separately, before each change, in step4/predictions.txt. Full commands and outputs are in step4/actual-output.txt and final-checks.txt.

- Original container ID: `812b6939008e17ae9b4277ac9ad00c4590526f0f63057d278d2803dbbdd8a111`.
- After `docker stop td01-web`, `docker ps -a --filter 'name=^/td01-web$'` showed Exited (0), and inspect reported `state=exited` with the original ID. Curl failed with exit code 7 (connection refused); its real error is saved in step4/stopped-http.txt.
- After `docker start td01-web`, inspect reported `state=running` and the same original ID. Curl returned HTTP 200 OK and the welcome page, saved in step4/restarted-http.txt.
- Start preserved the ID because stopping only ended the container's processes; the existing container object remained. Start launched processes in that same object.
- After a second stop, the labels `course.lab=TD01` and `course.environment=course-lab` and the original ID were checked before `docker rm "$original_id"`. Inspect then failed with `no such object`, ps -a had no matching entry, and curl failed with exit code 7. Image inspection still succeeded.
- `bash scripts/td01-run.sh` created ID `051b04e6e89da9e42957e984cfe942b0c31efaa4a5c2cfc668bfbb8a8a045cf2`. This differs because removal deleted the old container object and docker run created a new object, even though the name and image were reused.
- The recreated container returned HTTP 200 OK with the same NGINX welcome page. Its response is saved in step4/recreated-http.txt.
- Final verification compared the recreated container's `.Config.Image` to `$NGINX_IMAGE` and its `.Image` to the pinned image's local ID; both comparisons passed. The pinned reference is `nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`, with local image ID `sha256:7312fa98595737958df41e20f21a2880dd9775f455c6bf76e638024dc755d201`.
- A final curl returned HTTP 200 OK; final-http-headers.txt and final-http.html contain that response. `docker port td01-web` still showed `8080/tcp -> 127.0.0.1:8080` before cleanup.
- After verifying both course labels again, only the recreated td01-web container was stopped and removed by its exact ID. Final ps -a showed no td01-web. Image inspection still succeeded and scripts/td01-run.sh remained in place. The final socket check showed no listener on port 8080, leaving it available for TD2. No prune or unrelated removal was performed.

Core commands used (full expanded commands and outputs are in the transcripts):

```bash
. scripts/course-env.sh
original_id=$(docker inspect --format '{{.Id}}' td01-web)
docker stop td01-web
docker ps -a --filter 'name=^/td01-web$'
docker inspect --format 'id={{.Id}} state={{.State.Status}}' td01-web
curl --include --silent --show-error --fail --max-time 5 http://127.0.0.1:8080/
docker start td01-web
docker inspect --format '{{.Id}}' td01-web
docker stop td01-web
docker inspect --format '{{json .Config.Labels}}' td01-web
docker rm "$original_id"
docker image inspect "$NGINX_IMAGE"
bash scripts/td01-run.sh
docker inspect --format 'id={{.Id}} image={{.Config.Image}}' td01-web
curl --fail --silent --show-error --include http://127.0.0.1:8080/
# After checking the recreated container's labels:
container_id=$(docker inspect --format '{{.Id}}' td01-web)
docker stop "$container_id"
docker rm "$container_id"
docker ps -a --filter 'name=^/td01-web$'
docker image inspect "$NGINX_IMAGE"
ss -ltnp 'sport = :8080'
```

## Runtime inspection

The commands and actual output are saved in runtime-checks.txt.

- Container ID: `812b6939008e17ae9b4277ac9ad00c4590526f0f63057d278d2803dbbdd8a111`.
- Image: `nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`.
- State: `running`.
- `docker top td01-web` shows a live NGINX master process and twelve worker processes. This is evidence that the server processes are running.
- `docker port td01-web` shows `8080/tcp -> 127.0.0.1:8080`. Inspect also reports `HostIp=127.0.0.1`. This proves the published port uses the host's loopback interface rather than a wildcard address such as `0.0.0.0`.
- `curl --fail --show-error --include http://127.0.0.1:8080/` returned `HTTP/1.1 200 OK` and the HTML headed `Welcome to nginx!`. This proves an HTTP request through the host binding succeeds; a running process alone does not prove this.
- Logs also contain a browser request for `/` with status 200. The browser requested `/favicon.ico` and received 404 because that file is absent; the main page request succeeded.

## Initial launch

- Before starting, `docker ps -a --filter name=td01-web` showed no matching container, and `ss -ltnp 'sport = :8080'` showed no listener.
- Consulted `docker run --help` for the run flags.
- `bash -n scripts/td01-run.sh` passed.
- `bash scripts/td01-run.sh` created the container; its ID is in container-id.txt.
- The first curl request immediately after creation failed with a connection reset. A subsequent request returned HTTP 200 OK from nginx/1.29.8.
- response-headers.txt and response.html contain the successful real HTTP response.
- container-inspect.txt records the running state, both course labels, restart policy `no`, and the loopback port binding.
- Requested the browser URL with `xdg-open http://127.0.0.1:8080/`. The student still needs to confirm what is visible in the browser.

Successful response capture command:

```bash
curl --fail --show-error \
  --dump-header evidence/TD01/response-headers.txt \
  --output evidence/TD01/response.html \
  http://127.0.0.1:8080/
```

## Final cleanup check (2026-12-02)

A stopped `td01-web` container (created 2026-11-03T18:53:37Z, labels `course.lab=TD01`,
`course.environment=course-lab`) was still present from an additional run after the evidence
above. After checking its label and `exited` state, it was removed by name. The TD01 checkpoint
then reported no `td01-web` container and the pinned NGINX image kept
(`final-cleanup-check.txt`).
