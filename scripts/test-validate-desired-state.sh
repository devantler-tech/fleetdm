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

# 2. A shell syntax error in a device script fails.
dir="$(fresh shell-syntax)"
printf 'if then\n' >>"$dir/deploy/config/bootstrap-homebrew.sh"
expect "shell syntax error fails" 1 "$(run "$dir")"

# 3. A shellcheck warning (SC2046, unquoted command substitution) in a device
#    script fails. SC2046 still fires under the scripts' strict mode, unlike SC2164.
dir="$(fresh shellcheck)"
cat >>"$dir/deploy/config/deploy-dotfiles.sh" <<'SHELLCHECK_FIXTURE'
echo $(date)
SHELLCHECK_FIXTURE
expect "shellcheck warning fails" 1 "$(run "$dir")"

# 4. A malformed YAML file fails.
dir="$(fresh malformed-yaml)"
printf 'key: [unclosed\n' >"$dir/deploy/config/seeded-broken.yml"
expect "malformed YAML fails" 1 "$(run "$dir")"

# 5. A path the configuration names, but which does not exist, fails.
dir="$(fresh missing-path)"
rm "$dir/deploy/config/agent-options.yml"
expect "missing referenced path fails" 1 "$(run "$dir")"

# 5b. A file that the configuration names, but the release leaves out, fails.
dir="$(fresh unpublished-path)"
sed -i.bak 's#config/agent-options.yml#config/agent-options.yml.backup#' "$dir/deploy/kustomization.yaml"
expect "unpublished path fails" 1 "$(run "$dir")"

# 6. A missing global configuration file fails.
dir="$(fresh no-default)"
rm "$dir/deploy/config/default.yml"
expect "missing default.yml fails" 1 "$(run "$dir")"

# 7. A device-script directory that cannot be listed fails closed with exit 2, never a pass on the
#    scripts it could not see. Root ignores the permission, so the scenario is skipped there.
if [ "$(id -u)" -ne 0 ]; then
  dir="$(fresh inaccessible-directory)"
  mkdir "$dir/deploy/config/sealed"
  chmod 000 "$dir/deploy/config/sealed"
  expect "inaccessible script directory fails closed" 2 "$(run "$dir")"
  chmod 700 "$dir/deploy/config/sealed"
fi

# 8. A missing required tool fails closed with exit 2, never a pass.
dir="$(fresh no-tool)"
status=0
PATH="/nonexistent-tool-dir" /bin/bash "$validate" "$dir" >/dev/null 2>&1 || status=$?
expect "missing tool fails closed" 2 "$status"

# 9. A file for a separate fleet fails.
dir="$(fresh separate-fleet)"
mkdir "$dir/fleets"
printf 'name: Workstations\n' >"$dir/fleets/workstations.yml"
expect "separate fleet file fails" 1 "$(run "$dir")"

if [ "$failures" -gt 0 ]; then
  echo "test-validate-desired-state: $failures scenario(s) failed" >&2
  exit 1
fi
echo "test-validate-desired-state: all scenarios passed"
