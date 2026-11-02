#!/bin/zsh
set -euo pipefail

ROOT_DIRECTORY="${0:A:h:h}"

for required_path in \
  apps/macos \
  apps/web \
  services/api \
  packages/api-contracts \
  database/migrations \
  infra/railway \
  docs; do
  test -e "$ROOT_DIRECTORY/$required_path"
done

test ! -e "$ROOT_DIRECTORY/Projects"
test ! -e "$ROOT_DIRECTORY/Workspace.swift"
