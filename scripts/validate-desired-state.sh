#!/usr/bin/env bash
#
# Local checks of the Fleet desired state during private setup. The live dry
# run in .github/workflows/ci.yaml is the gate for resuming configuration apply.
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

# 1. Shell syntax and shellcheck for the apply script and the device scripts.
# A failed listing exits 2: read in a process substitution its status would be lost, and the checks
# would pass on scripts they never examined.
scripts=(gitops-fleets.sh)
listing="$(find lib -type f -name '*.sh' | sort)" || {
  echo "validate-desired-state: cannot list the device scripts under lib/" >&2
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

# 3. Every path that the global or fleet files name resolves, relative to the
#    file that names it. These paths are part of the apply contract (AGENTS.md).
[ -f default.yml ] || fail "default.yml, the global configuration, is missing"
for f in default.yml fleets/*.yml; do
  [ -f "$f" ] || continue
  dir="$(dirname "$f")"
  paths="$(yq e '[.. | select(tag == "!!map" and has("path")) | .path] | .[]' "$f")" || {
    fail "cannot read the paths $f names"
    continue
  }
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [ -e "$dir/$p" ] || fail "$f names a missing path: $p"
  done <<<"$paths"
done

# 4. Every fleet file has a name, and no two share one: gitops-fleets.sh refuses a duplicate
#    before it applies, so the server-free checks catch it first.
names=""
for f in fleets/*.yml; do
  name="$(yq e '.name // ""' "$f")" || {
    fail "cannot read the fleet name in $f"
    continue
  }
  [ -n "$name" ] || {
    fail "$f has no fleet name"
    continue
  }
  names+="$name"$'\n'
done
duplicates="$(printf '%s' "$names" | sort | uniq -d)"
[ -z "$duplicates" ] || fail "more than one fleet file uses the name: $duplicates"

if [ "$failures" -gt 0 ]; then
  echo "validate-desired-state: $failures check(s) failed" >&2
  exit 1
fi
echo "validate-desired-state: all server-free checks passed"
