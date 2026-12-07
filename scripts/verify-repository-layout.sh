#!/bin/sh
set -eu

SCRIPT_DIRECTORY=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIRECTORY=$(CDPATH= cd -- "$SCRIPT_DIRECTORY/.." && pwd)

for required_path in \
  apps/macos \
  apps/windows \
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
