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
  docker rm -fv "$id-fleet" "$id-mysql" "$id-valkey" >/dev/null 2>&1 || true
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
server_url=https://fleet.example.com
webhook_url=https://example.com/webhook
enroll_secret=test-enroll-secret-for-ci-only

gitops() {
  # In the server's network namespace: fleetctl allows plain HTTP to localhost only.
  docker run --rm --network "container:$id-fleet" -v "$repo:/repo:ro" -w /repo --entrypoint sh \
    -e "TOKEN=$token" -e "FLEET_URL=$server_url" -e "FLEET_WEBHOOK_URL=$webhook_url" \
    -e "FLEET_GLOBAL_ENROLL_SECRET=$enroll_secret" \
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

api() {
  curl -fsS -H "Authorization: Bearer $token" "$url/api/v1/fleet/$1"
}

# items prints the entries of the files that a section of default.yml names, keyed by name.
items() {
  local file
  yq -r ".$1[].path" "$repo/default.yml" | while IFS= read -r file; do
    yq -o=json '.' "$repo/$file"
  done | jq -s 'add | map({(.name): .}) | add'
}

failures=0
compare() {
  local what="$1" kind="$2" declared="$3" stored="$4" differences
  differences="$(jq -nr --arg kind "$kind" --argjson declared "$declared" --argjson stored "$stored" \
    -f "$repo/scripts/differences.jq")"
  if [ -z "$differences" ]; then
    echo "ok   $what: $(jq length <<<"$declared") as declared"
  else
    printf 'FAIL %s\n%s\n' "$what" "$differences" >&2
    failures=$((failures + 1))
  fi
}

# Fleet's API names the one automation that a policy has.
compare policies list \
  "$(items policies | jq 'map_values(if .webhooks_and_tickets_enabled then .automation_type = "webhook_or_ticket" else . end |
    del(.webhooks_and_tickets_enabled))')" \
  "$(api policies | jq '.policies | map({(.name): .}) | add')"
compare reports list "$(items reports)" "$(api reports | jq '.reports | map({(.name): .}) | add')"
compare labels list "$(items labels)" \
  "$(api labels | jq '.labels | map(select(.label_type == "regular") | {(.name): .}) | add')"
compare scripts list \
  "$(yq -r '.controls.scripts[].path' "$repo/default.yml" | while IFS= read -r file; do
    jq -n --arg name "${file##*/}" --rawfile content "$repo/$file" '{($name): {content: $content}}'
  done | jq -s add)" \
  "$(api scripts | jq -r '.scripts[] | "\(.id) \(.name)"' | while read -r script name; do
    api "scripts/$script?alt=media" | jq -Rs --arg name "$name" '{($name): {content: .}}'
  done | jq -s add)"

config="$(api config)"
compare "agent options" values "$(yq -o=json '.' "$repo/$(yq '.agent_options.path' "$repo/default.yml")")" \
  "$(jq .agent_options <<<"$config")"
compare "organization settings" values \
  "$(yq -o=json '.org_settings | del(.secrets)' "$repo/default.yml" |
    jq --arg server "$server_url" --arg webhook "$webhook_url" \
      'walk(if . == "$FLEET_URL" then $server elif . == "$FLEET_WEBHOOK_URL" then $webhook else . end)')" "$config"
compare "enroll secrets" values \
  "$(yq -o=json '.org_settings.secrets' "$repo/default.yml" |
    jq --arg secret "$enroll_secret" 'map(.secret | if . == "$FLEET_GLOBAL_ENROLL_SECRET" then $secret else . end)')" \
  "$(api spec/enroll_secret | jq '.spec.secrets | map(.secret)')"
exit "$((failures > 0))"
