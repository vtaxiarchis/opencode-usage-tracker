#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Regenerate the app icon when the generator changes; the .icns is checked in
# so a clean build needs no extra tooling.
if [ ! -f "$ROOT/Resources/AppIcon.icns" ] || [ ! -f "$ROOT/docs/logo.png" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ROOT/Resources/AppIcon.icns" ]; then
    swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/AppIcon.icns" "$ROOT/docs/logo.png"
fi

swift build -c release --product OpenCodeUsage --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --product OpenCodeUsage --arch arm64 --arch x86_64 --show-bin-path)"

APP="$ROOT/build/OpenCodeUsage.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/OpenCodeUsage" "$APP/Contents/MacOS/OpenCodeUsage"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signing keeps macOS permissions stable across rebuilds.
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || \
    echo "warning: ad-hoc codesign failed (the app will still run)"

echo "$APP"
