#!/usr/bin/env bash
# Starts an image of the app without any platform key and checks that it answers, asks for the password and keeps its
# data when a new container takes over the disk: web/test/docker_smoke.sh radar-web
set -euo pipefail

image=$1
password=$(openssl rand -hex 8)
secret=$(openssl rand -hex 64)
container=
disk=$(docker volume create)
clean_up() {
  status=$?
  if [ -n "$container" ]; then
    [ $status = 0 ] || docker logs "$container"
    docker rm -fv "$container" > /dev/null
  fi
  docker volume rm "$disk" > /dev/null
  exit $status
}
trap clean_up EXIT

start() {
  [ -z "$container" ] || docker rm -fv "$container" > /dev/null
  container=$(docker run -d -p 127.0.0.1::3000 -e RADAR_PASSWORD="$password" -e SECRET_KEY_BASE="$secret" "$@" "$image")
}

status() { curl -s -o /dev/null -w '%{http_code}' "$@" "http://$(docker port "$container" 3000 | head -1)$path" || true; }

# A command in a running container is root, so it goes through the entrypoint as well.
run() { docker exec "$container" bin/docker-entrypoint "$@"; }

user_of_the_app() { docker exec "$container" awk '/^Uid/ { print $2 }' /proc/1/status; }

check() {
  if [ "$2" != "$3" ]; then echo "FAILED $1: expected $2, got $3"; exit 1; fi
  echo "ok $1"
}

wait_until_up() {
  path=/up
  for _ in $(seq 30); do [ "$(status)" = 200 ] && break; sleep 1; done
  check "$1" 200 "$(status)"
}

# Without the copy, the disk belongs to root, as it does on some hosts.
root_disk="type=volume,src=$disk,dst=/app/web/storage,volume-nocopy"
check "the disk belongs to root" 0 \
  "$(docker run --rm --mount "$root_disk" --entrypoint stat "$image" -c %u /app/web/storage)"
start --mount "$root_disk"
wait_until_up "starts on a disk of root"
path=/hotels
check "asks for the password" 401 "$(status)"
check "opens with the password" 200 "$(status -u "team:$password")"
check "does not run as root" 1000 "$(user_of_the_app)"
check "holds no .env file" "" "$(docker exec "$container" find /app -name '.env*')"
run bin/rails runner 'LiveSearch.spend!' > /dev/null
start --mount "$root_disk"
wait_until_up "starts again in a new container"
check "keeps the count of searches" 239 "$(run bin/rails runner 'print LiveSearch.remaining')"

start --user 1000
wait_until_up "starts on a host that does not allow root"
check "runs as user 1000 there" 1000 "$(user_of_the_app)"
