#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"

PLUGIN_DIR="${OPENCODE_PLUGIN_DIR:-$HOME/.config/opencode/plugins}"
mkdir -p "$PLUGIN_DIR"
ln -sfn "$ROOT" "$PLUGIN_DIR/opencode-usage-tracker"
echo "Linked plugin: $PLUGIN_DIR/opencode-usage-tracker -> $ROOT"

./macos/install.sh
