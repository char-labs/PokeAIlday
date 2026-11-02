#!/bin/sh
set -eu

SCRIPT_DIRECTORY=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIRECTORY=$(CDPATH= cd -- "$SCRIPT_DIRECTORY/.." && pwd)
WORKSPACE_FILE="$ROOT_DIRECTORY/pnpm-workspace.yaml"

test -f "$WORKSPACE_FILE"
grep -Fqx '  - apps/*' "$WORKSPACE_FILE"
grep -Fqx '  - packages/*' "$WORKSPACE_FILE"
if grep -Fq 'services/api' "$WORKSPACE_FILE"; then
  printf '%s\n' "services/api must remain a Gradle project, not a pnpm workspace package" >&2
  exit 1
fi
