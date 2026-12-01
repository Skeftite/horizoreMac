#!/bin/zsh
# Turns an exported Horizore app into an installer: Horizore-<version>.pkg next to the app.
#
#   ./make-pkg.sh ~/Desktop/Horizore.app
#   ./make-pkg.sh "Releases/Horizore 1.8.0.app"
#
# Whatever the app is called here, the installer always installs it as /Applications/Horizore.app,
# so every update replaces the previous one instead of adding a second copy. It is not signed, so
# macOS asks people to allow it once in System Settings ▸ Privacy & Security ▸ Open Anyway.
set -e

APP="${1:?Usage: ./make-pkg.sh /path/to/Horizore.app}"
[[ -d "$APP" ]] || { echo "Not found: $APP"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="$(dirname "$APP")/Horizore-$VERSION.pkg"

# Package a copy named exactly "Horizore.app"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Horizore.app"

productbuild --component "$STAGE/Horizore.app" /Applications "$OUT"
echo "Created $OUT"
echo "Upload it to Supabase Storage ▸ releases, then add a row for version $VERSION (see PUBLISHING.md)."
