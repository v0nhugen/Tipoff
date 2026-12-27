#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$(mktemp -d "${TMPDIR:-/tmp}/tipoff-build.XXXXXX")"
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/Tipoff.app"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"
xcrun swiftc "$ROOT/macos/"*.swift \
  -o "$APP/Contents/MacOS/Tipoff" \
  -framework AppKit -framework WebKit -framework PDFKit \
  -module-cache-path "$BUILD/module-cache"
cp "$ROOT/macos/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/macos/Tipoff.icns" "$APP/Contents/Resources/"
cp "$ROOT/src/"*.html "$ROOT/src/"*.css "$ROOT/src/"*.js "$APP/Contents/Resources/web/"
mkdir -p "$APP/Contents/Resources/web/assets/team_logos"
cp "$ROOT/assets/tipoff logo.png" "$APP/Contents/Resources/web/assets/"
cp "$ROOT/assets/team_logos/"*.svg "$APP/Contents/Resources/web/assets/team_logos/"
codesign --force --sign - "$APP"
codesign --verify "$APP"

# Only replace the generated bundle after a successful build.
rm -rf "$ROOT/Tipoff.app"
mv "$APP" "$ROOT/Tipoff.app"
echo "Built: $ROOT/Tipoff.app"
