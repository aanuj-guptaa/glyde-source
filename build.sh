#!/bin/bash
# Builds the app into ./build. Usage: ./build.sh [--run]
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh

swift build -c release
APP="build/$APP_NAME.app"
rm -rf build/*.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp .build/release/EdgePad "$APP/Contents/MacOS/$APP_NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sparkle, for automatic updates.
SPARKLE=$(find .build/artifacts -path "*macos-arm64_x86_64/Sparkle.framework" -maxdepth 6 | head -1)
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true

FEED=""
if [[ -n "$SITE_URL" ]]; then FEED="${SITE_URL%/}/$(echo "$APP_NAME" | tr '[:upper:]' '[:lower:]')/appcast.xml"; fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Free for everyone.</string>
  <key>BrandWebsite</key><string>$SITE_URL</string>
  <key>GlydeUpdatesRepo</key><string>$GITHUB_REPO</string>
  <key>SUFeedURL</key><string>$FEED</string>
  <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>UTExportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key><string>$BUNDLE_ID.layout</string>
      <key>UTTypeDescription</key><string>$APP_NAME Layout</string>
      <key>UTTypeConformsTo</key><array><string>public.json</string><string>public.data</string></array>
      <key>UTTypeTagSpecification</key>
      <dict><key>public.filename-extension</key><array><string>glyde</string><string>edgepad</string></array></dict>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>$APP_NAME Layout</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>$BUNDLE_ID.layout</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  # Signed for this Mac only.
  codesign --force --sign - "$APP"
else
  # Developer ID, with the hardened runtime Apple's notarization requires. Inside out, as Sparkle documents.
  S="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  sign() { codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$@"; }
  sign "$S/XPCServices/Installer.xpc"
  sign --preserve-metadata=entitlements "$S/XPCServices/Downloader.xpc"
  sign "$S/Autoupdate"
  sign "$S/Updater.app"
  sign "$APP/Contents/Frameworks/Sparkle.framework"
  sign "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION, build $BUILD)"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x "$APP_NAME" || true
  pkill -x EdgePad || true
  sleep 0.5
  open "$APP"
fi
