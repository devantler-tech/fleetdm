#!/usr/bin/env bash
#
# Local checks of the Fleet desired state that need no server. test-apply.sh applies it to a
# throwaway Fleet server.
#
# Usage: validate-desired-state.sh [repository-root]
# Exit: 0 all checks pass, 1 at least one check failed, 2 a required tool is missing.

set -euo pipefail

root="${1:-.}"
cd "$root"

# Fail closed: a missing tool must never read as a pass.
command -v shellcheck >/dev/null 2>&1 || {
  echo "validate-desired-state: shellcheck is required" >&2
  exit 2
}
command -v yq >/dev/null 2>&1 || {
  echo "validate-desired-state: yq is required" >&2
  exit 2
}
yq --version 2>&1 | grep -q 'version v4' || {
  echo "validate-desired-state: yq v4 (mikefarah) is required" >&2
  exit 2
}

shopt -s nullglob
failures=0
fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

# 1. Shell syntax and shellcheck for the device scripts.
# A failed listing exits 2: read in a process substitution its status would be lost, and the checks
# would pass on scripts they never examined.
scripts=()
listing="$(find deploy/config -type f -name '*.sh' | sort)" || {
  echo "validate-desired-state: cannot list the device scripts under deploy/config/" >&2
  exit 2
}
while IFS= read -r f; do
  [ -n "$f" ] || continue
  scripts+=("$f")
done <<<"$listing"
for f in "${scripts[@]}"; do
  bash -n "$f" || fail "shell syntax: $f"
done
shellcheck -S warning "${scripts[@]}" || fail "shellcheck reported findings in the scripts above"

# 2. Every YAML file in the repository parses.
listing="$(find . -path ./.git -prune -o \( -name '*.yml' -o -name '*.yaml' \) -type f -print | sort)" || {
  echo "validate-desired-state: cannot list the YAML files" >&2
  exit 2
}
while IFS= read -r f; do
  [ -n "$f" ] || continue
  yq e '.' "$f" >/dev/null 2>&1 || fail "YAML does not parse: $f"
done <<<"$listing"

# 3. Every path that default.yml names exists. These paths are part of the apply contract
#    (AGENTS.md).
if [ -f deploy/config/default.yml ]; then
  paths="$(yq e '[.. | select(tag == "!!map" and has("path")) | .path] | .[]' deploy/config/default.yml)" ||
    fail "cannot read the paths default.yml names"
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [ -e "deploy/config/$p" ] || fail "default.yml names a missing path: $p"
    FILE="config/$p" yq -e '.configMapGenerator[0].files[] | select(. == strenv(FILE))' deploy/kustomization.yaml >/dev/null 2>&1 ||
      fail "deploy/kustomization.yaml does not publish a file that default.yml names: $p"
  done <<<"$paths"
else
  fail "default.yml, the configuration, is missing"
fi

# 4. No file for a separate fleet: the free tier skips it, and fleetctl still reports success.
fleets=(fleets/*.yml fleets/*.yaml deploy/config/fleets/*)
[ "${#fleets[@]}" -eq 0 ] || fail "separate fleets need Fleet's paid tier: ${fleets[*]}"

if [ "$failures" -gt 0 ]; then
  echo "validate-desired-state: $failures check(s) failed" >&2
  exit 1
fi
echo "validate-desired-state: all server-free checks passed"
