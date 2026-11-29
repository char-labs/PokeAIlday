#!/bin/zsh
# Copies a built Debug app to /Users/Shared/PokeAIlday Debug and opens it there.
# mDNSResponder runs as _mdnsresponder and cannot read inside the home folder (~/Library is 700). After a rebuild
# changes the bundle, it cannot read the app's NSBonjourServices and refuses nearby trade/battle with NoAuth (-65555).
# A world-readable copy keeps the same signature, so the keychain and local network permission stay.
# Usage: open-debug-app.sh [PokeAIlday.app]   (default: this checkout's Xcode DerivedData Debug build)
set -euo pipefail
workspace=${0:A:h:h}/PokeAIlday.xcworkspace
default_app() {
  # Xcode names each DerivedData folder after a hash; its info.plist names the workspace it builds.
  for folder in ~/Library/Developer/Xcode/DerivedData/PokeAIlday-*(N/); do
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :WorkspacePath' "$folder/info.plist" 2>/dev/null)" == "$workspace" ]] \
      && { echo "$folder/Build/Products/Debug/PokeAIlday.app"; return; }
  done
}
source_app=${1:-$(default_app)}
target_dir="/Users/Shared/PokeAIlday Debug"
target="$target_dir/PokeAIlday.app"
[[ -d "$source_app" ]] || { echo "no such app: $source_app" >&2; exit 1; }

osascript -e 'tell application id "com.pokeailday.macos.debug" to quit' 2>/dev/null || true
for _ in {1..20}; do [[ -n "$(lsappinfo find bundleid=com.pokeailday.macos.debug)" ]] || break; sleep 0.5; done
mkdir -p "$target_dir"
rm -rf "$target"
ditto "$source_app" "$target"
codesign --verify "$target"
"$(dirname "$0")/unregister-stale-debug-apps.sh" "$target" >/dev/null
open "$target"
echo "opened $target"
