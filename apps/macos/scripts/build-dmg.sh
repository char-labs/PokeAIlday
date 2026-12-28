#!/bin/zsh
set -euo pipefail

SCRIPT_DIRECTORY="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIRECTORY:h}"
OUTPUT_DIRECTORY="$PROJECT_ROOT/build"
DERIVED_DATA="$OUTPUT_DIRECTORY/DerivedData"
REPOSITORY_ROOT="$PROJECT_ROOT/../.."
MANIFEST="$REPOSITORY_ROOT/PUBLIC-SOURCE.json"
CONFIGURATION=Release
DMG_PATH="$OUTPUT_DIRECTORY/PokeAIlday.dmg"
if [[ "${1:-}" == --public-preview ]]; then
  CONFIGURATION=Debug
  DMG_PATH="$OUTPUT_DIRECTORY/PokeAIlday-public-preview.dmg"
  [[ -f "$MANIFEST" ]] || { print -u2 "Export the public source snapshot first."; exit 1; }
elif (( $# != 0 )); then
  print -u2 "Usage: $0 [--public-preview]"
  exit 2
fi
SIGNING_IDENTITY="${POKEAILDAY_DEVELOPER_ID:--}"
NOTARY_PROFILE="${POKEAILDAY_NOTARY_PROFILE:-}"
BUILD_FLAGS=()
PACKAGE_SIGNING_FLAGS=()
if [[ "$SIGNING_IDENTITY" != - || -n "$NOTARY_PROFILE" ]]; then
  if [[ "$CONFIGURATION" != Release || "$SIGNING_IDENTITY" != "Developer ID Application: "* || -z "$NOTARY_PROFILE" ]]; then
    print -u2 "For notarized Release builds, set POKEAILDAY_DEVELOPER_ID and POKEAILDAY_NOTARY_PROFILE."
    exit 1
  fi
  if ! security find-identity -v -p codesigning | grep -Fq "\"$SIGNING_IDENTITY\""; then
    print -u2 "Developer ID Application identity is not available in the Keychain."
    exit 1
  fi
  xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null
  BUILD_FLAGS=(ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_STYLE=Manual CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO DEVELOPMENT_TEAM="${${SIGNING_IDENTITY##*\(}%\)}")
  PACKAGE_SIGNING_FLAGS=(--options runtime --timestamp)
fi
if [[ -f "$MANIFEST" ]]; then
  python3 "$REPOSITORY_ROOT/scripts/export-public-source.py" verify "$REPOSITORY_ROOT"
elif [[ -f "$REPOSITORY_ROOT/scripts/prepare-private-assets.py" ]]; then
    python3 "$REPOSITORY_ROOT/scripts/prepare-private-assets.py"
fi

cd "$PROJECT_ROOT"
if [[ "$CONFIGURATION" == Release ]]; then
  KEY_TOOL="$SCRIPT_DIRECTORY/local-save-key.swift"
  [[ -f "$KEY_TOOL" ]] || { print -u2 "Missing private release tooling: $KEY_TOOL"; exit 1; }
  # A fresh checkout or a cleaned build directory can reuse the owner’s Release config.
  owner_analytics="$HOME/Library/Application Support/PokeAIlday-release/analytics.xcconfig"
  if [[ ! -f "$REPOSITORY_ROOT/build/analytics.xcconfig" && -f "$owner_analytics" ]]; then
    BUILD_FLAGS+=(-xcconfig "$owner_analytics")
  fi
  swift "$KEY_TOOL" generate-source
fi
mkdir -p "$OUTPUT_DIRECTORY"
STAGING_DIRECTORY=$(mktemp -d "$OUTPUT_DIRECTORY/dmg-staging.XXXXXX")
trap 'rm -rf -- "$STAGING_DIRECTORY"' EXIT
tuist generate --no-open
xcodebuild \
  -workspace PokeAIlday.xcworkspace \
  -scheme PokeAIlday \
  -configuration "$CONFIGURATION" \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" \
  "${BUILD_FLAGS[@]}" \
  build

APP="$DERIVED_DATA/Build/Products/$CONFIGURATION/PokeAIlday.app"
if [[ "$CONFIGURATION" == Release ]]; then
  python3 "$REPOSITORY_ROOT/scripts/release_analytics.py" "$APP"
  [[ -n "$(plutil -extract PokeAIldayGitHubClientID raw "$APP/Contents/Info.plist")" ]] || { print -u2 "The GitHub App Client ID is missing; the GitHub profile pet would be off."; exit 1; }
  test ! -e "$APP/Contents/Resources/AppIcon-Debug.icns"
fi
codesign --verify --deep --strict "$APP"
test -f "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
test -f "$APP/Contents/Resources/AppIcon.icns"
if [[ -f "$MANIFEST" ]]; then
  python3 "$REPOSITORY_ROOT/scripts/export-public-source.py" verify "$REPOSITORY_ROOT" --app "$APP"
fi
PACKAGED_APP="$STAGING_DIRECTORY/PokeAIlday.app"
cp -R "$APP" "$PACKAGED_APP"
if [[ "$CONFIGURATION" == Release ]]; then
  # Names help reverse engineering; crash reports only need offsets and the dSYM kept below. Sparkle stays as shipped.
  for framework in "$PACKAGED_APP"/Contents/Frameworks/*.framework(N); do
    [[ "${framework:t}" == Sparkle.framework ]] && continue
    strip -x -S -T "$framework/Versions/A/${framework:t:r}"
    codesign --force --sign "$SIGNING_IDENTITY" "${PACKAGE_SIGNING_FLAGS[@]}" "$framework"
  done
  strip -x -S -T "$PACKAGED_APP/Contents/MacOS/PokeAIlday"
  packaged_symbols=$(nm "$PACKAGED_APP/Contents/MacOS/PokeAIlday")
  if [[ "$packaged_symbols" == *OwnerBuildSaveKey* ]]; then
    print -u2 "The packaged app still names the save key code."
    exit 1
  fi
fi
NOTICES_DIRECTORY="$PACKAGED_APP/Contents/Resources/Notices"
mkdir -p "$NOTICES_DIRECTORY"
cp "$REPOSITORY_ROOT/LICENSE" "$REPOSITORY_ROOT/THIRD_PARTY_NOTICES.md" "$NOTICES_DIRECTORY/"
cp "$REPOSITORY_ROOT/docs/operations/macos-privacy.md" "$NOTICES_DIRECTORY/PRIVACY.md"
cp -R "$REPOSITORY_ROOT/licenses" "$NOTICES_DIRECTORY/licenses"
if [[ -n "$NOTARY_PROFILE" ]]; then
  SPARKLE_FRAMEWORK="$PACKAGED_APP/Contents/Frameworks/Sparkle.framework"
  SPARKLE_VERSION="$SPARKLE_FRAMEWORK/Versions/B"
  for item in "$SPARKLE_VERSION"/XPCServices/*.xpc "$SPARKLE_VERSION/Autoupdate" "$SPARKLE_VERSION/Updater.app" "$SPARKLE_FRAMEWORK"; do
    codesign --force --sign "$SIGNING_IDENTITY" --preserve-metadata=entitlements "${PACKAGE_SIGNING_FLAGS[@]}" "$item"
  done
fi
swift "$SCRIPT_DIRECTORY/render-dmg-background.swift" "$PACKAGED_APP/Contents/Resources" \
  "$PACKAGED_APP/Contents/Resources/InstallBackground.tiff"
codesign --force --sign "$SIGNING_IDENTITY" --preserve-metadata=entitlements "${PACKAGE_SIGNING_FLAGS[@]}" "$PACKAGED_APP"
codesign --verify --deep --strict "$PACKAGED_APP"
if [[ "$CONFIGURATION" == Release ]]; then
  "$PACKAGED_APP/Contents/MacOS/PokeAIlday" --verify-battle-catalogs
fi
# dmgbuild writes the Finder layout on headless build hosts as well as desktop Macs.
python3 -m venv "$STAGING_DIRECTORY/dmg-tooling"
"$STAGING_DIRECTORY/dmg-tooling/bin/pip" --disable-pip-version-check install \
  "dmgbuild==1.6.5" "ds_store==1.3.1" "mac_alias==2.2.2"
"$STAGING_DIRECTORY/dmg-tooling/bin/python" "$SCRIPT_DIRECTORY/dmg-layout.py" "$PACKAGED_APP" PokeAIlday "$DMG_PATH"

if [[ -n "$NOTARY_PROFILE" ]]; then
  codesign --force --sign "$SIGNING_IDENTITY" --timestamp "$DMG_PATH"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
fi

if [[ "$CONFIGURATION" == Release ]]; then
  # app_crashed sends only frame offsets; this dSYM turns them into lines (spec 2026-12-04-crash-diagnostics). Not uploaded.
  DSYM_PATH="${DMG_PATH%.dmg}.app.dSYM"
  rm -rf -- "$DSYM_PATH"
  ditto "$APP.dSYM" "$DSYM_PATH"
  print "Kept $DSYM_PATH"
fi

print "Created $DMG_PATH"
