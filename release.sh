#!/bin/bash
# Makes the download: build/release/Glyde.dmg
#   ./release.sh            build the .dmg only
#   ./release.sh --publish  also create a GitHub release with it (needs `gh` signed in)
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh

BIN=.build/artifacts/sparkle/Sparkle/bin
OUT=build/release
mkdir -p "$OUT"

# Automatic updates need a signing key (made once, kept in your login keychain).
if [[ -n "$SITE_URL" && -z "$SPARKLE_PUBLIC_KEY" ]]; then
  echo "Updates are on (SITE_URL is set) but there's no update key in config.sh yet."
  "$BIN/generate_keys"
  echo "Copy the public key above into SPARKLE_PUBLIC_KEY in config.sh and run ./release.sh again."
  echo "Back up the private key: $BIN/generate_keys -x ~/glyde-update-key-BACKUP (keep it private)"
  exit 1
fi

./build.sh
APP="build/$APP_NAME.app"

# The disk image: the app, a shortcut to Applications, and how to open it the first time.
DMG="$OUT/$APP_NAME.dmg"
STAGE=$(mktemp -d)
ditto "$APP" "$STAGE/$APP_NAME.app"
if [[ "$SIGN_IDENTITY" == "-" && "${OPEN_NOTE:-no}" == "yes" ]]; then
  cat > "$STAGE/How to open $APP_NAME.txt" <<TXT
How to open $APP_NAME the first time

$APP_NAME is free. It isn't signed with an Apple developer account yet,
so your Mac asks you to confirm it once.

1. Drag $APP_NAME onto the Applications folder, then open it from Applications.
2. If your Mac says it can't check $APP_NAME for malicious software, click Done.
   Then open System Settings > Privacy & Security, scroll down,
   click "Open Anyway" next to $APP_NAME, and confirm.
   (On macOS 14 Sonoma you can instead right-click $APP_NAME > Open > Open.)
3. The welcome window shows you how to allow Accessibility. That's it.

Needs a Mac with Apple silicon and macOS 14 Sonoma or later.
Version $VERSION
TXT
fi
# The window people see when they open the download: big icons and an arrow to Applications.
# dmgbuild writes the layout itself (no Finder scripting); it lives in build/tools.
if [[ ! -x build/tools/bin/dmgbuild ]]; then
  python3 -m venv build/tools && build/tools/bin/pip install -q dmgbuild
fi
NOTE=""
[[ -f "$STAGE/How to open $APP_NAME.txt" ]] && NOTE="$STAGE/How to open $APP_NAME.txt"
rm -f "$DMG"
build/tools/bin/dmgbuild -s Resources/dmg-settings.py \
  -D app_path="$STAGE/$APP_NAME.app" -D note_path="$NOTE" -D background=Resources/dmg-background.tiff \
  "$APP_NAME" "$DMG" >/dev/null
rm -rf "$STAGE"

# Apple's notarization check, once SIGN_IDENTITY is a Developer ID.
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  echo "Sending to Apple for notarization (usually a few minutes)…"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi

# The update feed, when updates are on. Upload build/release/updates to <SITE_URL>/<name>/.
if [[ -n "$SITE_URL" ]]; then
  SLUG=$(echo "$APP_NAME" | tr '[:upper:]' '[:lower:]')
  mkdir -p "$OUT/updates"
  cp "$DMG" "$OUT/updates/$APP_NAME-$VERSION.dmg"
  "$BIN/generate_appcast" --download-url-prefix "${SITE_URL%/}/$SLUG/" "$OUT/updates"
fi

echo "Made $DMG ($(du -h "$DMG" | cut -f1 | xargs), version $VERSION)"

if [[ "${1:-}" == "--publish" ]]; then
  gh release create "v$VERSION" "$DMG" --repo "$GITHUB_REPO" --title "$APP_NAME $VERSION" \
    --notes "Download $APP_NAME.dmg below. Needs a Mac with Apple silicon and macOS 14 or later. The first time, see the steps on the website."
  echo "Published: https://github.com/$GITHUB_REPO/releases/tag/v$VERSION"
fi
