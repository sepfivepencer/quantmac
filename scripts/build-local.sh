#!/bin/bash
# Build on an Apple Silicon Mac with Command Line Tools. No Xcode project generation needed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
# Cloud-synced project directories may add Finder metadata during signing.
BUNDLE="$(mktemp -d "${TMPDIR:-/tmp}/quantmac-compile.XXXXXX")"
trap 'rm -rf "$BUNDLE"' EXIT
APP="$BUNDLE/QuantMac.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -parse-as-library -O -whole-module-optimization \
  QuantMac/*.swift QuantMac/*/*.swift -o "$APP/Contents/MacOS/QuantMac"
sed -e 's/$(EXECUTABLE_NAME)/QuantMac/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/app.quantmac.desktop/g' \
    -e 's/$(PRODUCT_NAME)/QuantMac/g' -e 's/$(MARKETING_VERSION)/2.1.0/g' -e 's/$(CURRENT_PROJECT_VERSION)/3/g' \
    -e 's/$(MACOSX_DEPLOYMENT_TARGET)/14.0/g' QuantMac/Info.plist > "$APP/Contents/Info.plist"
plutil -insert CFBundleIconFile -string AppIcon "$APP/Contents/Info.plist"
cp -R SampleData "$APP/Contents/Resources/"
cp QuantMac/Study/{course.json,weekly.csv} "$APP/Contents/Resources/"
if [[ -f Resources/market.sqlite ]]; then
  cp Resources/market.sqlite "$APP/Contents/Resources/"
fi
mkdir "$BUNDLE/AppIcon.iconset"
for size in 16 32 128 256 512; do
  cp "QuantMac/Assets.xcassets/AppIcon.appiconset/icon_$size.png" "$BUNDLE/AppIcon.iconset/icon_${size}x${size}.png"
  cp "QuantMac/Assets.xcassets/AppIcon.appiconset/icon_$((size*2)).png" "$BUNDLE/AppIcon.iconset/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$BUNDLE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"
ditto -c -k --keepParent --norsrc --noextattr "$APP" "$BUNDLE/QuantMac.app.zip"
if [[ -e dist/QuantMac.app ]]; then mv dist/QuantMac.app "$BUNDLE/previous.app"; fi
mv "$APP" dist/
mv "$BUNDLE/QuantMac.app.zip" dist/
echo "Built $PWD/dist/QuantMac.app"
