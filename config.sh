# Everything about the app's identity, in one place. build.sh and release.sh read this file.

APP_NAME="Glyde"                 # shown in the menu bar, Finder, System Settings
VERSION="0.9.0"                  # the version people see; raise it for every release
BUILD="1"                        # a whole number; must go up by at least 1 for every release

# Where people get it. The download is the newest GitHub release of this repository.
GITHUB_REPO="aanuj-guptaa/glyde"
BUNDLE_ID="io.github.aanuj-guptaa.glyde"   # the app's permanent ID; don't change it after people install

# A website for automatic updates. Empty = updates off (right for unsigned builds: every
# update would need Accessibility allowed again anyway). Set it once the app is Apple-signed.
SITE_URL=""

# Automatic updates (Sparkle). The public half of the update-signing key; release.sh prints it.
SPARKLE_PUBLIC_KEY=""

# Signing. "-" signs just for this Mac. After joining Apple's Developer Program, put your
# "Developer ID Application: Your Name (TEAMID)" here (see `security find-identity -v -p codesigning`).
SIGN_IDENTITY="-"
# For Apple's notarization check: the profile saved with
#   xcrun notarytool store-credentials glyde-notary --apple-id YOU@EXAMPLE.COM --team-id TEAMID
NOTARY_PROFILE="glyde-notary"
OPEN_NOTE="no"   # "yes" puts a "How to open" note in the download
