#!/bin/bash
# Installs the OpenCode usage plugin for the current user.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="${OPENCODE_PLUGIN_DIR:-$HOME/.config/opencode/plugins/opencode-usage-tracker}"

# Older installs symlinked the whole repository here. Replace that with a real
# directory holding just the plugin so `install` never writes into the repo.
if [ -L "$PLUGIN_DIR" ]; then
    rm "$PLUGIN_DIR"
fi

mkdir -p "$PLUGIN_DIR"
install -m 0644 "$ROOT/adapters/opencode/opencode-usage-tracker/index.ts" "$PLUGIN_DIR/index.ts"

echo "OpenCode: plugin installed at $PLUGIN_DIR"
echo "Restart OpenCode or run /reload to pick it up."
