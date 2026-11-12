#!/bin/zsh
set -euo pipefail

SCRIPT_DIRECTORY="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIRECTORY:h}"
OUTPUT_DIRECTORY="$PROJECT_ROOT/build"
DERIVED_DATA="$OUTPUT_DIRECTORY/DerivedData"
STAGING_DIRECTORY="$OUTPUT_DIRECTORY/dmg-staging"
DMG_PATH="$OUTPUT_DIRECTORY/pokeAIlday.dmg"

rm -rf "$OUTPUT_DIRECTORY"
mkdir -p "$STAGING_DIRECTORY"

cd "$PROJECT_ROOT"
# Release must seal saves with the owner's key; the private tool is not in the repository.
KEY_TOOL="$SCRIPT_DIRECTORY/local-save-key.swift"
[[ -f "$KEY_TOOL" ]] || { print -u2 "Missing private release tooling: $KEY_TOOL"; exit 1; }
swift "$KEY_TOOL" generate-source
tuist generate --no-open
xcodebuild \
  -workspace PokeAIlday.xcworkspace \
  -scheme PokeAIlday \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY=- \
  build

codesign --verify --deep --strict "$DERIVED_DATA/Build/Products/Release/PokeAIlday.app"
test -f "$DERIVED_DATA/Build/Products/Release/PokeAIlday.app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
test -f "$DERIVED_DATA/Build/Products/Release/PokeAIlday.app/Contents/Resources/AppIcon.icns"
cp -R "$DERIVED_DATA/Build/Products/Release/PokeAIlday.app" "$STAGING_DIRECTORY/pokeAIlday.app"
ln -s /Applications "$STAGING_DIRECTORY/Applications"
hdiutil create \
  -volname pokeAIlday \
  -srcfolder "$STAGING_DIRECTORY" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

print "Created $DMG_PATH"
