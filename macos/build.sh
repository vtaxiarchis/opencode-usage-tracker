#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

# Regenerate the app icon when the generator changes; the .icns is checked in
# so a clean build needs no extra tooling.
ICON_SOURCE="$PWD/Resources/AppIcon.icns"
if [ ! -f "$ICON_SOURCE" ] || [ "$PWD/scripts/make-icon.swift" -nt "$ICON_SOURCE" ]; then
    swift "$PWD/scripts/make-icon.swift" "$ICON_SOURCE"
fi

APP="$PWD/build/OpenCodeUsage.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/OpenCodeUsage" "$APP/Contents/MacOS/OpenCodeUsage"
cp Info.plist "$APP/Contents/Info.plist"
cp "$ICON_SOURCE" "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
