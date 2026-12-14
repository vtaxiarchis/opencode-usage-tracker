#!/bin/bash
# Prints a quick health check for OpenCode Usage.
# Usage: ./scripts/doctor.sh [--test]
set -u

ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  warn  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; }

APP="$HOME/Applications/OpenCodeUsage.app"
BIN="$APP/Contents/MacOS/OpenCodeUsage"
PLUGIN="$HOME/.config/opencode/plugins/opencode-usage-tracker/index.ts"

echo "OpenCode Usage doctor"
echo

if pgrep -x OpenCodeUsage >/dev/null 2>&1; then
    ok "OpenCodeUsage is running"
else
    fail "OpenCodeUsage is not running (expected ~/Applications/OpenCodeUsage.app)"
fi

if [ -x "$BIN" ]; then
    ok "App bundle installed at $APP"
else
    fail "App bundle missing at $APP (run scripts/install.sh)"
fi

if [ -f "$PLUGIN" ]; then
    ok "OpenCode plugin installed"
else
    fail "OpenCode plugin missing at $PLUGIN (run scripts/install-plugin.sh)"
fi

if [ -f "$HOME/.local/share/opencode/opencode.db" ]; then
    ok "OpenCode credential database found"
else
    fail "No OpenCode database at ~/.local/share/opencode/opencode.db (run opencode auth login)"
fi

if [ -f "$HOME/.local/state/opencode/service.json" ] || [ -f "$HOME/.config/opencode/service.json" ]; then
    ok "OpenCode service file found"
else
    warn "OpenCode service file not found (Go meters are hidden until OpenCode is running)"
fi

if [ "${1:-}" = "--test" ]; then
    echo
    echo "Fetching usage..."
    if [ -x "$BIN" ]; then
        "$BIN" --selftest
    else
        fail "Cannot run --selftest without the app bundle"
    fi
fi
