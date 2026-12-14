#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="${DEST:-$HOME/Applications}"
mkdir -p "$DEST"
rm -rf "$DEST/OpenCodeUsage.app"
cp -R "build/OpenCodeUsage.app" "$DEST/OpenCodeUsage.app"
codesign --force --deep --sign - "$DEST/OpenCodeUsage.app" >/dev/null 2>&1 || true

echo "Installed $DEST/OpenCodeUsage.app"
echo "Open it with: open \"$DEST/OpenCodeUsage.app\""
