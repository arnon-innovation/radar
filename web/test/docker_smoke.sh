#!/usr/bin/env bash
# Starts an image of the app without any platform key and checks that it answers, asks for the password and keeps its
# data over a restart: web/test/docker_smoke.sh radar-web
set -euo pipefail

password=$(openssl rand -hex 8)
container=$(docker run -d -p 127.0.0.1::3000 -e RADAR_PASSWORD="$password" -e SECRET_KEY_BASE="$(openssl rand -hex 64)" "$1")
trap 'status=$?; [ $status = 0 ] || docker logs "$container"; docker rm -fv "$container" > /dev/null; exit $status' EXIT

status() { curl -s -o /dev/null -w '%{http_code}' "$@" "http://$(docker port "$container" 3000 | head -1)$path" || true; }

check() {
  if [ "$2" != "$3" ]; then echo "FAILED $1: expected $2, got $3"; exit 1; fi
  echo "ok $1"
}

wait_until_up() {
  path=/up
  for _ in $(seq 30); do [ "$(status)" = 200 ] && break; sleep 1; done
  check "$1" 200 "$(status)"
}

wait_until_up "starts"
path=/hotels
check "asks for the password" 401 "$(status)"
check "opens with the password" 200 "$(status -u "team:$password")"
check "does not run as root" 1000 "$(docker exec "$container" id -u)"
check "holds no .env file" "" "$(docker exec "$container" find /app -name '.env*')"
docker exec "$container" bin/rails runner 'LiveSearch.spend!' > /dev/null
docker restart "$container" > /dev/null
wait_until_up "starts again"
check "keeps the count of searches" 239 "$(docker exec "$container" bin/rails runner 'print LiveSearch.remaining')"
