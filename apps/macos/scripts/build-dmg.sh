#!/bin/zsh
set -euo pipefail

SCRIPT_DIRECTORY="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIRECTORY:h}"
OUTPUT_DIRECTORY="$PROJECT_ROOT/build"
DERIVED_DATA="$OUTPUT_DIRECTORY/DerivedData"
REPOSITORY_ROOT="$PROJECT_ROOT/../.."
MANIFEST="$REPOSITORY_ROOT/PUBLIC-SOURCE.json"
CONFIGURATION=Release
DMG_PATH="$OUTPUT_DIRECTORY/pokeAIlday.dmg"
if [[ "${1:-}" == --public-preview ]]; then
  CONFIGURATION=Debug
  DMG_PATH="$OUTPUT_DIRECTORY/pokeAIlday-public-preview.dmg"
  [[ -f "$MANIFEST" ]] || { print -u2 "Export the public source snapshot first."; exit 1; }
elif (( $# != 0 )); then
  print -u2 "Usage: $0 [--public-preview]"
  exit 2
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
  CODE_SIGN_IDENTITY=- \
  build

APP="$DERIVED_DATA/Build/Products/$CONFIGURATION/PokeAIlday.app"
codesign --verify --deep --strict "$APP"
test -f "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
test -f "$APP/Contents/Resources/AppIcon.icns"
if [[ -f "$MANIFEST" ]]; then
  python3 "$REPOSITORY_ROOT/scripts/export-public-source.py" verify "$REPOSITORY_ROOT" --app "$APP"
fi
PACKAGED_APP="$STAGING_DIRECTORY/pokeAIlday.app"
cp -R "$APP" "$PACKAGED_APP"
NOTICES_DIRECTORY="$PACKAGED_APP/Contents/Resources/Notices"
mkdir -p "$NOTICES_DIRECTORY"
cp "$REPOSITORY_ROOT/LICENSE" "$REPOSITORY_ROOT/THIRD_PARTY_NOTICES.md" "$NOTICES_DIRECTORY/"
cp "$REPOSITORY_ROOT/docs/operations/macos-privacy.md" "$NOTICES_DIRECTORY/PRIVACY.md"
cp -R "$REPOSITORY_ROOT/licenses" "$NOTICES_DIRECTORY/licenses"
codesign --force --sign - --preserve-metadata=entitlements,flags "$PACKAGED_APP"
codesign --verify --deep --strict "$PACKAGED_APP"
hdiutil create \
  -volname pokeAIlday \
  -srcfolder "$STAGING_DIRECTORY" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

print "Created $DMG_PATH"
