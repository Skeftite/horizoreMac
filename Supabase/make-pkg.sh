#!/bin/zsh
# Turns an exported Horizore app into an installer: Horizore-<version>.pkg next to the app.
#
#   ./make-pkg.sh ~/Desktop/Horizore.app
#   ./make-pkg.sh "Releases/Horizore 1.8.0.app"
#
# Whatever the app is called here, the installer always installs it as /Applications/Horizore.app and
# replaces the one already there, so an update never leaves two copies:
#   • the app is packaged under the exact name "Horizore.app";
#   • relocation is off, so Installer doesn't go looking for another copy of Horizore elsewhere on the
#     Mac (e.g. a test build) and update that one instead of the one in Applications.
# It is not signed, so macOS asks people to allow it once in System Settings ▸ Privacy & Security ▸
# Open Anyway.
set -e

APP="${1:?Usage: ./make-pkg.sh /path/to/Horizore.app}"
[[ -d "$APP" ]] || { echo "Not found: $APP"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
IDENTIFIER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")
OUT="$(dirname "$APP")/Horizore-$VERSION.pkg"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/root"
ditto "$APP" "$STAGE/root/Horizore.app"

# Describe the app, then switch relocation off
pkgbuild --analyze --root "$STAGE/root" "$STAGE/components.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$STAGE/components.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$STAGE/components.plist"

pkgbuild --root "$STAGE/root" --component-plist "$STAGE/components.plist" \
    --identifier "$IDENTIFIER.pkg" --version "$VERSION" --install-location /Applications \
    "$STAGE/Horizore-component.pkg" >/dev/null
# Installer refuses Macs older than the app's minimum macOS (LSMinimumSystemVersion)
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist" 2>/dev/null || echo "12.0")
/usr/libexec/PlistBuddy -c "Add :os array" -c "Add :os:0 string $MIN_OS" "$STAGE/requirements.plist" >/dev/null
productbuild --product "$STAGE/requirements.plist" --package "$STAGE/Horizore-component.pkg" "$OUT" >/dev/null

echo "Created $OUT"
echo "Upload it to Supabase Storage ▸ releases, then add a row for version $VERSION (see PUBLISHING.md)."
