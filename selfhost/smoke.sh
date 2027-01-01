#!/usr/bin/env bash
# Smoke test for the self-host image: Postgres + the image, then sign up and open a project.
# Usage: selfhost/smoke.sh ghcr.io/avghq/plasmic:sha-<commit>
set -uo pipefail
IMG="${1:?image reference required}"
fail=0

docker network create plasmic-smoke >/dev/null
docker run -d --name plasmic-db --network plasmic-smoke \
  -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=smoke-admin-pw postgres:18 >/dev/null
until docker exec plasmic-db pg_isready -U postgres >/dev/null 2>&1; do sleep 2; done

docker run -d --name plasmic --network plasmic-smoke -p 3004:3004 \
  -e PUBLIC_URL=http://localhost:3004 \
  -e POSTGRES_HOST=plasmic-db -e POSTGRES_ADMIN_PASSWORD=smoke-admin-pw \
  -e WAB_DB_PASSWORD=smoke-wab-pw -e SESSION_SECRET=smoke-session-secret \
  -e PLASMIC_ENCRYPTION_KEY=smoke-legacy-key -e PLASMIC_ENCRYPTION_KEY_V2=smoke-v2-seed \
  "$IMG" >/dev/null

echo "waiting for the app ..."
ok=0
for i in $(seq 1 120); do
  if curl -sf -o /dev/null http://127.0.0.1:3004/; then ok=1; break; fi
  if [ "$(docker inspect -f '{{.State.Running}}' plasmic)" != "true" ]; then break; fi
  sleep 5
done
if [ "$ok" != 1 ]; then echo "FAIL: app did not answer on :3004"; docker logs plasmic 2>&1 | tail -120; exit 1; fi
echo "ok: / answers"

check() { # name, command
  if eval "$2" >/tmp/check.out 2>&1; then echo "ok: $1"; else echo "FAIL: $1"; head -c 600 /tmp/check.out; fail=1; fi
}

check "index.html served" "curl -sf http://127.0.0.1:3004/ | grep -qi '<html'"
check "canvas host page served" "curl -sf http://127.0.0.1:3004/static/host.html | grep -qi 'plasmic'"

JAR=/tmp/smoke.jar
CSRF=$(curl -s -c $JAR -b $JAR http://127.0.0.1:3004/api/v1/auth/csrf | sed -n 's/.*"csrf":"\([^"]*\)".*/\1/p')
echo "csrf token length: ${#CSRF}"
resp=$(curl -s -c $JAR -b $JAR -H "x-csrf-token: $CSRF" -H 'content-type: application/json' \
  -d '{"email":"smoke@example.org","password":"Sm0ke-Test-Passw0rd-xyz","firstName":"Smoke","lastName":"Test"}' \
  http://127.0.0.1:3004/api/v1/auth/sign-up)
echo "sign-up response: $(echo "$resp" | head -c 300)"
check "sign-up succeeds" "echo '$resp' | grep -q '\"status\":true'"
check "session works" "curl -sf -b $JAR http://127.0.0.1:3004/api/v1/auth/self | grep -q 'smoke@example.org'"

# Informational: creating a project needs seeded pieces in some versions.
echo "create-project response: $(curl -s -b $JAR -H "x-csrf-token: $CSRF" -H 'content-type: application/json' -d '{"name":"smoke"}' http://127.0.0.1:3004/api/v1/projects | head -c 400)"

echo "--- app log tail ---"
docker logs plasmic 2>&1 | tail -60
echo "--- memory ---"
docker stats --no-stream --format '{{.Name}} {{.MemUsage}}' plasmic plasmic-db
exit $fail
