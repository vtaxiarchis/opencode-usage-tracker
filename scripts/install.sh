#!/bin/bash
# Builds OpenCodeUsage, installs it to ~/Applications and installs the plugin.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$HOME/Applications/OpenCodeUsage.app"

"$ROOT/scripts/build.sh" >/dev/null

mkdir -p "$HOME/Applications"
pkill -x OpenCodeUsage 2>/dev/null || true
sleep 0.3

rm -rf "$DEST"
cp -R "$ROOT/build/OpenCodeUsage.app" "$DEST"

"$ROOT/scripts/install-plugin.sh"

open "$DEST"

echo
echo "OpenCode Usage installed at $DEST and launched."
echo "Look for the OpenCode mark in the menu bar."
