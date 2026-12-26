#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED="${DERIVED_DATA:-$ROOT/build}"
DIST="$ROOT/dist"

cd "$ROOT"

if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  bash scripts/test.sh
fi

if [[ "$(xcode-select -p)" == */CommandLineTools ]]; then
  bash scripts/build-local.sh
  APP="$DIST/QuantMac.app"
else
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
fi
if [[ ! -d "$APP" ]]; then
  echo "Build succeeded but $APP was not found." >&2
  exit 1
fi

mkdir -p "$DIST"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/quantmac-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
DMG_STAGE="$STAGE/image"
mkdir -p "$DMG_STAGE"
ditto --norsrc --noextattr "$APP" "$DMG_STAGE/QuantMac.app"
codesign --verify --deep --strict "$DMG_STAGE/QuantMac.app"
ditto -c -k --keepParent --norsrc --noextattr "$DMG_STAGE/QuantMac.app" "$STAGE/QuantMac.app.zip"
mv "$STAGE/QuantMac.app.zip" "$DIST/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "QuantMac" -srcfolder "$DMG_STAGE" -ov -format UDZO "$STAGE/QuantMac.dmg"
mv "$STAGE/QuantMac.dmg" "$DIST/"

echo "Packaged:"
echo "  $DIST/QuantMac.app.zip"
echo "  $DIST/QuantMac.dmg"
