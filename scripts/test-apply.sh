#!/usr/bin/env bash
#
# Applies the configuration to a throwaway Fleet server on the free tier, as production runs it, and
# reads it back. Needs Docker. Everything it starts is removed again.

set -euo pipefail

# Keep Fleet's version equal to the server that platform deploys.
fleet_image=fleetdm/fleet:v5.0.1@sha256:d275699e4c9697b241eda92d73c3716edac27c8e5a4336513761851161e7350c
fleetctl_image=fleetdm/fleetctl:v5.0.1@sha256:d569d02b2959159601dcf15f2cbe615275717d5e01d80795816bb2b6403d5c66
mysql_image=mysql:8.4@sha256:40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea
valkey_image=valkey/valkey:8-alpine@sha256:082126f460d612af52b7266ca1b20e870a2f03487c680fabd1d6c053f6d2d6b1

repo="$(cd "$(dirname "$0")/.." && pwd)"
id="fleet-apply-test-$$"
work="$(mktemp -d)"

# shellcheck disable=SC2329 # The trap runs it.
cleanup() {
  docker rm -f "$id-fleet" "$id-mysql" "$id-valkey" >/dev/null 2>&1 || true
  docker network rm "$id" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

wait_for() {
  local what="$1"
  shift
  for _ in $(seq 1 60); do
    if "$@" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "test-apply: $what did not become ready" >&2
  docker logs --tail 30 "$id-$what" >&2 || true
  exit 1
}

docker network create "$id" >/dev/null
docker run -d --name "$id-mysql" --network "$id" -e MYSQL_ALLOW_EMPTY_PASSWORD=yes \
  -e MYSQL_DATABASE=fleet -e MYSQL_USER=fleet -e MYSQL_PASSWORD=fleet "$mysql_image" >/dev/null
docker run -d --name "$id-valkey" --network "$id" "$valkey_image" >/dev/null
# Over TCP: while MySQL initialises, it answers only on its socket.
wait_for mysql docker exec "$id-mysql" mysql -h 127.0.0.1 --user=fleet --password=fleet -e 'SELECT 1' fleet

server_env=(
  -e "FLEET_MYSQL_ADDRESS=$id-mysql:3306" -e FLEET_MYSQL_DATABASE=fleet
  -e FLEET_MYSQL_USERNAME=fleet -e FLEET_MYSQL_PASSWORD=fleet
  -e "FLEET_REDIS_ADDRESS=$id-valkey:6379" -e FLEET_SERVER_TLS=false
  -e "FLEET_SERVER_PRIVATE_KEY=$(openssl rand -hex 16)"
)
docker run --rm --network "$id" "${server_env[@]}" "$fleet_image" fleet prepare db --no-prompt
docker run -d --name "$id-fleet" --network "$id" -p 127.0.0.1::8080 "${server_env[@]}" "$fleet_image" >/dev/null
url="http://$(docker port "$id-fleet" 8080/tcp)"
wait_for fleet curl -fsS "$url/healthz"

password="Aa1!$(openssl rand -hex 12)"
token="$(jq -n --arg password "$password" '{
  admin: {admin: true, email: "test@example.com", name: "test", password: $password},
  org_info: {org_name: "test"}, server_url: "http://localhost:8080"}' |
  curl -fsS -d @- "$url/api/v1/setup" | jq -er .token)"

# Placeholder values: nothing here reaches a real device or address.
gitops() {
  # In the server's network namespace: fleetctl allows plain HTTP to localhost only.
  docker run --rm --network "container:$id-fleet" -v "$repo:/repo:ro" -w /repo --entrypoint sh \
    -e "TOKEN=$token" -e FLEET_URL=https://fleet.example.com \
    -e FLEET_WEBHOOK_URL=https://example.com/webhook -e FLEET_GLOBAL_ENROLL_SECRET=test-enroll-secret-for-ci-only \
    "$fleetctl_image" -c '
      fleetctl config set --config /tmp/fleet --address http://localhost:8080 --token "$TOKEN" >/dev/null
      fleetctl gitops --config /tmp/fleet -f default.yml "$@"' gitops "$@" 2>&1 | tee "$work/log"
  # fleetctl reports success for a file it skipped.
  if grep -F '[!] skipping' "$work/log"; then
    echo "test-apply: Fleet skipped part of the configuration" >&2
    exit 1
  fi
}
gitops --dry-run
gitops
gitops

failures=0
count() {
  local what="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then
    echo "ok   $what: $got"
  else
    echo "FAIL $what: Fleet has $got, the files declare $want" >&2
    failures=$((failures + 1))
  fi
}
api() {
  curl -fsS -H "Authorization: Bearer $token" "$url/api/v1/fleet/$1"
}
declared() {
  yq ea '[.[]] | length' "$repo"/lib/macos/"$1"/*.yml
}
policies="$(api policies)"
count policies "$(declared policies)" "$(jq '.policies | length' <<<"$policies")"
count reports "$(declared reports)" "$(api reports | jq '.reports | length')"
count scripts "$(find "$repo/lib/macos/scripts" -name '*.sh' | wc -l | tr -d ' ')" "$(api scripts | jq '.scripts | length')"
count labels "$(declared labels)" "$(api labels | jq '[.labels[] | select(.label_type == "regular")] | length')"
exit "$((failures > 0))"
