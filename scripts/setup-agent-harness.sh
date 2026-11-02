#!/bin/sh
set -eu

repo_root=$(git rev-parse --show-toplevel)
git -C "$repo_root" config --local core.hooksPath .githooks
printf 'Enabled repository hooks for this checkout: %s/.githooks\n' "$repo_root"
