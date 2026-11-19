#!/bin/sh
set -eu

SCRIPT_DIRECTORY=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIRECTORY=$(CDPATH= cd -- "$SCRIPT_DIRECTORY/.." && pwd)
TARGET_DIRECTORY="$ROOT_DIRECTORY/.claude/skills"
mkdir -p "$TARGET_DIRECTORY"

# Skills stay user-owned; checkout-local links avoid vendoring personal tooling.
for source_root in "$HOME/.agents/skills" "$HOME/.codex/skills"; do
  test -d "$source_root" || continue
  for source in "$source_root"/*; do
    test -f "$source/SKILL.md" || continue
    name=$(basename "$source")
    # An alias should not register the same skill twice.
    test ! -L "$source" || continue
    target="$TARGET_DIRECTORY/$name"
    if test -e "$target" || test -L "$target"; then
      printf 'Kept existing skill entry: %s\n' "$name"
      continue
    fi
    ln -s "$source" "$target"
    printf 'Linked shared skill: %s\n' "$name"
  done
done

# The owner's harness (skills, agents, rules) lives in the Obsidian vault; absent elsewhere.
python3 "$ROOT_DIRECTORY/scripts/link-harness.py"

printf '\nRestart Claude Code in this checkout; check /memory, /skills and /agents.\n'
printf 'Only skill files are linked. Plugin tools and agents require Claude-native installation.\n'
