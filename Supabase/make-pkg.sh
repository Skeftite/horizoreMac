#!/bin/zsh
# Turns an exported Horizore.app into an installer: Horizore-<version>.pkg next to the app.
#
#   ./make-pkg.sh ~/Desktop/Horizore.app
#
# The installer puts Horizore in /Applications (or replaces it where it already is). It is not signed,
# so macOS asks people to allow it once in System Settings ▸ Privacy & Security ▸ Open Anyway.
set -e

APP="${1:?Usage: ./make-pkg.sh /path/to/Horizore.app}"
[[ -d "$APP" ]] || { echo "Not found: $APP"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="$(dirname "$APP")/Horizore-$VERSION.pkg"

productbuild --component "$APP" /Applications "$OUT"
echo "Created $OUT"
echo "Upload it to Supabase Storage ▸ releases, then add a row for version $VERSION (see PUBLISHING.md)."
