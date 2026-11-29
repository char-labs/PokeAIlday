#!/bin/zsh
# Unregisters every LaunchServices record of the Debug app (com.pokeailday.macos.debug) except the one to keep.
# mDNSResponder checks a Bonjour service type against NSBonjourServices in the app record LaunchServices returns for
# the bundle ID, so an older Debug build (another worktree, a scratch copy) can make it refuse with NoAuth (-65555).
# Only unregisters: no app is moved or deleted, and an app opened again registers itself again.
# Usage: unregister-stale-debug-apps.sh <PokeAIlday.app to keep> [--dry-run]
set -euo pipefail
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
keep=${1:?usage: $0 <PokeAIlday.app to keep> [--dry-run]}
keep=${keep:A}
[[ -d "$keep" ]] || { echo "no such app: $keep" >&2; exit 1; }

"$lsregister" -dump | awk '
  /^-+$/ { if (id == "com.pokeailday.macos.debug" && path != "") print path; id = ""; path = ""; next }
  /^path:/ { sub(/^path: +/, ""); sub(/ \(0x[0-9a-f]+\)$/, ""); path = $0 }
  /^identifier:/ { id = $2 }
' | sort -u | while IFS= read -r app; do
  [[ "$app" == "$keep" ]] && { echo "keep        $app"; continue; }
  echo "unregister  $app"
  [[ "${2:-}" == "--dry-run" ]] || "$lsregister" -u "$app"
done
