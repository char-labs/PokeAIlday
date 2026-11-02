#!/bin/zsh
set -euo pipefail

ROOT_DIRECTORY="${0:A:h:h}"
WORKSPACE_FILE="$ROOT_DIRECTORY/pnpm-workspace.yaml"

test -f "$WORKSPACE_FILE"
grep -Fqx '  - apps/*' "$WORKSPACE_FILE"
grep -Fqx '  - packages/*' "$WORKSPACE_FILE"
if grep -Fq 'services/api' "$WORKSPACE_FILE"; then
  print -u2 "services/api must remain a Gradle project, not a pnpm workspace package"
  exit 1
fi
