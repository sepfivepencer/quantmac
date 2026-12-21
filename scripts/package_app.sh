#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED="${DERIVED_DATA:-$ROOT/build}"
DIST="$ROOT/dist"

cd "$ROOT"

if [[ ! -d QuantMac.xcodeproj ]]; then
  if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate
  else
    echo "QuantMac.xcodeproj is missing and xcodegen is not installed." >&2
    exit 1
  fi
fi

xcodebuild \
  -project QuantMac.xcodeproj \
  -scheme QuantMac \
  -configuration "$CONFIGURATION" \
  -derivedDataPath "$DERIVED" \
  -destination "platform=macOS" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  build

APP="$DERIVED/Build/Products/$CONFIGURATION/QuantMac.app"
if [[ ! -d "$APP" ]]; then
  echo "Build succeeded but $APP was not found." >&2
  exit 1
fi

rm -rf "$DIST"
mkdir -p "$DIST"
ditto -c -k --keepParent "$APP" "$DIST/QuantMac.app.zip"

DMG_STAGE="$DIST/dmg"
mkdir -p "$DMG_STAGE"
cp -R "$APP" "$DMG_STAGE/QuantMac.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "QuantMac" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DIST/QuantMac.dmg"
rm -rf "$DMG_STAGE"

echo "Packaged:"
echo "  $DIST/QuantMac.app.zip"
echo "  $DIST/QuantMac.dmg"
