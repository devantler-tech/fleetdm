#!/usr/bin/env bash

# -e: Immediately exit if any command has a non-zero exit status.
# -x: Print all executed commands to the terminal.
# -u: Exit if an undefined variable is used.
# -o pipefail: Exit if any command in a pipeline fails.
set -exuo pipefail

FLEET_GITOPS_DIR="${FLEET_GITOPS_DIR:-.}"
FLEET_GLOBAL_FILE="${FLEET_GLOBAL_FILE:-$FLEET_GITOPS_DIR/default.yml}"
FLEETCTL="${FLEETCTL:-fleetctl}"
FLEET_DRY_RUN_ONLY="${FLEET_DRY_RUN_ONLY:-false}"
FLEET_DELETE_OTHER_FLEETS="${FLEET_DELETE_OTHER_FLEETS:-true}"

# Check for existence of the global file in case the script is used
# on repositories that define fleets without a global file.
if [ -f "$FLEET_GLOBAL_FILE" ]; then
  # Validate that global file contains org_settings
  grep -Exq "^org_settings:.*" "$FLEET_GLOBAL_FILE"
else
  FLEET_DELETE_OTHER_FLEETS=false
fi

if compgen -G "$FLEET_GITOPS_DIR/fleets/*.yml" >/dev/null; then
  # Validate that every fleet has a unique name.
  # This is a limited check that assumes all fleet files contain the phrase: `name: <fleet_name>`
  # A `!`-negated pipeline never trips `set -e`, so the result is tested explicitly.
  duplicate_fleet_names="$(perl -nle 'print $1 if /^name:\s*(.+)$/' "$FLEET_GITOPS_DIR"/fleets/*.yml | sort | uniq -d)"
  if [ -n "$duplicate_fleet_names" ]; then
    echo "gitops-fleets: more than one fleet file uses the name: $duplicate_fleet_names" >&2
    exit 1
  fi
fi

args=()
if [ -f "$FLEET_GLOBAL_FILE" ]; then
  args=(-f "$FLEET_GLOBAL_FILE")
fi

for fleet_file in "$FLEET_GITOPS_DIR"/fleets/*.yml; do
  if [ -f "$fleet_file" ]; then
    args+=(-f "$fleet_file")
  fi
done
if [ "$FLEET_DELETE_OTHER_FLEETS" = true ]; then
  args+=(--delete-other-fleets)
fi

# Dry run
$FLEETCTL gitops "${args[@]}" --dry-run
if [ "$FLEET_DRY_RUN_ONLY" = true ]; then
  exit 0
fi

# Real run
$FLEETCTL gitops "${args[@]}"
