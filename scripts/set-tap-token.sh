#!/bin/bash
# Replaces the TAP_GITHUB_TOKEN repository secret with a fine-grained PAT
# scoped only to the Homebrew tap repository.
#
# Create the token at https://github.com/settings/personal-access-tokens/new:
#   Repository access: Only select repositories -> vtaxiarchis/homebrew-opencode-usage-tracker
#   Permissions: Contents -> Read and write (Metadata read-only is automatic)
# Then run this script (the token is read hidden from stdin):
#   ./scripts/set-tap-token.sh
set -euo pipefail

APP_REPO="vtaxiarchis/opencode-usage-tracker"
TAP_REPO="vtaxiarchis/homebrew-opencode-usage-tracker"
UNRELATED_REPO="vtaxiarchis/AgentPing"

if [ -t 0 ]; then
    read -r -s -p "Fine-grained PAT: " TOKEN
    echo
else
    IFS= read -r TOKEN
fi
TOKEN="$(printf '%s' "$TOKEN" | tr -d '[:space:]')"
if [ -z "$TOKEN" ]; then
    echo "error: no token provided" >&2
    exit 1
fi

repo_json="$(GH_TOKEN="$TOKEN" gh api "repos/$TAP_REPO" 2>/dev/null)" || {
    echo "error: token cannot read $TAP_REPO" >&2
    exit 1
}
can_push="$(printf '%s' "$repo_json" | python3 -c 'import json,sys; print(str(json.load(sys.stdin).get("permissions", {}).get("push", False)).lower())')"
if [ "$can_push" != "true" ]; then
    echo "error: token needs Contents read/write on $TAP_REPO" >&2
    exit 1
fi

if GH_TOKEN="$TOKEN" gh api "repos/$UNRELATED_REPO" >/dev/null 2>&1; then
    echo "error: refusing an over-privileged token (it can read $UNRELATED_REPO)" >&2
    echo "       create a fine-grained PAT limited to $TAP_REPO" >&2
    exit 1
fi

printf '%s' "$TOKEN" | gh secret set TAP_GITHUB_TOKEN -R "$APP_REPO"
echo "Updated TAP_GITHUB_TOKEN on $APP_REPO (scoped to $TAP_REPO)."
