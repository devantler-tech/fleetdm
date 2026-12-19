#!/usr/bin/env bash
#
# Self-test for validate-desired-state.sh. The current tree must pass, and each
# seeded defect must fail. A check that passes on broken input is a defect, so
# every scenario runs against a fresh copy of the tree.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
validate="$repo/scripts/validate-desired-state.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0

# fresh copies the tree, without its git metadata, into a new directory.
fresh() {
  local dir="$work/$1"
  mkdir -p "$dir"
  tar --exclude=.git -C "$repo" -cf - . | tar -C "$dir" -xf -
  printf '%s' "$dir"
}

# run executes the validator against a directory and returns its exit status.
run() {
  local status=0
  "$validate" "$1" >/dev/null 2>&1 || status=$?
  printf '%s' "$status"
}

expect() {
  local name="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then
    echo "ok   $name (exit $got)"
  else
    echo "FAIL $name: want exit $want, got $got" >&2
    failures=$((failures + 1))
  fi
}

# 1. The current tree passes.
dir="$(fresh pristine)"
expect "current tree passes" 0 "$(run "$dir")"

# 2. A shell syntax error in the apply script fails.
dir="$(fresh shell-syntax)"
printf 'if then\n' >>"$dir/gitops-fleets.sh"
expect "shell syntax error fails" 1 "$(run "$dir")"

# 3. A shellcheck warning (SC2046, unquoted command substitution) in a device
#    script fails. SC2046 still fires under the scripts' strict mode, unlike SC2164.
dir="$(fresh shellcheck)"
cat >>"$dir/lib/macos/scripts/deploy-dotfiles.sh" <<'SHELLCHECK_FIXTURE'
echo $(date)
SHELLCHECK_FIXTURE
expect "shellcheck warning fails" 1 "$(run "$dir")"

# 4. A malformed YAML file fails.
dir="$(fresh malformed-yaml)"
printf 'key: [unclosed\n' >"$dir/fleets/seeded-broken.yml"
expect "malformed YAML fails" 1 "$(run "$dir")"

# 5. A path the fleet file names, but which does not exist, fails.
dir="$(fresh missing-path)"
sed -i.bak 's#../lib/all/agent-options.yml#../lib/all/seeded-missing.yml#' "$dir/fleets/workstations.yml"
expect "missing referenced path fails" 1 "$(run "$dir")"

# 6. A missing global configuration file fails.
dir="$(fresh no-default)"
rm "$dir/default.yml"
expect "missing default.yml fails" 1 "$(run "$dir")"

# 7. A device-script directory that cannot be listed fails closed with exit 2, never a pass on the
#    scripts it could not see. Root ignores the permission, so the scenario is skipped there.
if [ "$(id -u)" -ne 0 ]; then
  dir="$(fresh inaccessible-directory)"
  mkdir "$dir/lib/sealed"
  chmod 000 "$dir/lib/sealed"
  expect "inaccessible script directory fails closed" 2 "$(run "$dir")"
  chmod 700 "$dir/lib/sealed"
fi

# 8. A missing required tool fails closed with exit 2, never a pass.
dir="$(fresh no-tool)"
status=0
PATH="/nonexistent-tool-dir" /bin/bash "$validate" "$dir" >/dev/null 2>&1 || status=$?
expect "missing tool fails closed" 2 "$status"

# 9. Two fleet files with the same fleet name fail.
dir="$(fresh duplicate-fleet-name)"
cp "$dir/fleets/workstations.yml" "$dir/fleets/seeded-duplicate.yml"
expect "duplicate fleet name fails" 1 "$(run "$dir")"

# 10. The apply script refuses a duplicate fleet name before it runs fleetctl. The stub stands in
#     for fleetctl and records whether it was called.
dir="$(fresh apply-duplicate-fleet-name)"
cp "$dir/fleets/workstations.yml" "$dir/fleets/seeded-duplicate.yml"
printf '#!/bin/sh\ntouch "%s/fleetctl-called"\n' "$dir" >"$dir/fleetctl-stub"
chmod +x "$dir/fleetctl-stub"
status=0
FLEET_GITOPS_DIR="$dir" FLEETCTL="$dir/fleetctl-stub" FLEET_DRY_RUN_ONLY=true \
  bash "$dir/gitops-fleets.sh" >/dev/null 2>&1 || status=$?
[ ! -e "$dir/fleetctl-called" ] || status="fleetctl ran"
expect "apply script refuses a duplicate fleet name" 1 "$status"

if [ "$failures" -gt 0 ]; then
  echo "test-validate-desired-state: $failures scenario(s) failed" >&2
  exit 1
fi
echo "test-validate-desired-state: all scenarios passed"
