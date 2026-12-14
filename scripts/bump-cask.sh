#!/bin/bash
# Updates the Homebrew tap cask to a released version and checksum.
# Usage: ./scripts/bump-cask.sh <version> <sha256>
# Requires the gh CLI authenticated with write access to the tap repository.
# Set TAP_REPO to override vtaxiarchis/homebrew-opencode-usage-tracker.
set -euo pipefail

VERSION="${1:-}"
SHA="${2:-}"
if [ -z "$VERSION" ] || [ -z "$SHA" ]; then
    echo "usage: $0 <version> <sha256>" >&2
    exit 2
fi
VERSION="${VERSION#v}"

TAP_REPO="${TAP_REPO:-vtaxiarchis/homebrew-opencode-usage-tracker}"
CASK_PATH="Casks/opencode-usage-tracker.rb"

file_json="$(gh api "repos/$TAP_REPO/contents/$CASK_PATH")"
file_sha="$(printf '%s' "$file_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["sha"])')"
content="$(printf '%s' "$file_json" | python3 -c 'import base64,json,sys; print(base64.b64decode(json.load(sys.stdin)["content"]).decode(), end="")')"

updated="$(printf '%s' "$content" | sed -E \
    -e "s/^(  version )\"[^\"]+\"/\1\"$VERSION\"/" \
    -e "s/^(  sha256 )\"[A-Fa-f0-9]+\"/\1\"$SHA\"/")"

if [ "$updated" = "$content" ]; then
    echo "Homebrew cask already at $VERSION ($SHA)"
    exit 0
fi

if ! printf '%s' "$updated" | grep -q "version \"$VERSION\"" || \
   ! printf '%s' "$updated" | grep -q "sha256 \"$SHA\""; then
    echo "error: could not find version/sha256 lines in $CASK_PATH" >&2
    exit 1
fi

payload="$(
    VERSION="$VERSION" UPDATED="$updated" FILE_SHA="$file_sha" python3 - <<'PY'
import base64, json, os
print(json.dumps({
    "message": f"Update opencode-usage-tracker to {os.environ['VERSION']}",
    "content": base64.b64encode(os.environ["UPDATED"].encode()).decode(),
    "sha": os.environ["FILE_SHA"],
    "branch": "main",
}))
PY
)"

printf '%s' "$payload" | gh api -X PUT "repos/$TAP_REPO/contents/$CASK_PATH" --input - >/dev/null
echo "Updated $TAP_REPO $CASK_PATH to $VERSION"
