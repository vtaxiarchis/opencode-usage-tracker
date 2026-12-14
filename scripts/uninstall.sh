#!/bin/bash
# Removes OpenCodeUsage, the OpenCode plugin and its saved preferences.
set -euo pipefail

pkill -x OpenCodeUsage 2>/dev/null || true
rm -rf "$HOME/Applications/OpenCodeUsage.app"
rm -rf "$HOME/Library/Application Support/OpenCodeUsage"

PLUGIN_DIR="${OPENCODE_PLUGIN_DIR:-$HOME/.config/opencode/plugins/opencode-usage-tracker}"
rm -rf "$PLUGIN_DIR"

defaults delete ai.opencode.usage 2>/dev/null || true

echo "OpenCode Usage removed."
