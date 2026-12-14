# Security

## Reporting a vulnerability

Please report security issues privately through GitHub's
[Report a vulnerability](https://github.com/vtaxiarchis/opencode-usage-tracker/security/advisories/new)
form rather than opening a public issue.

Include what you did, what happened, and which part of the project is affected
(the macOS app or the OpenCode plugin). You can expect an initial reply within a
few days.

## How credentials are handled

This project never stores or transmits credentials to any server other than
OpenCode's own:

- The plugin gets the active `opencode` credential from OpenCode's integration
  layer.
- The macOS app reads the same credential from `~/.local/share/opencode/opencode.db`
  in read-only mode (`sqlite3 -readonly`), or uses `OPENCODE_API_KEY` if that
  environment variable is set.
- The OAuth access token is sent only to `https://opencode.ai/console/api/v2`
  as a bearer token. Nothing is written to disk.
- The local service password from `~/.local/state/opencode/service.json` is sent
  only to `http://127.0.0.1:<port>` with HTTP Basic auth.
- There is no telemetry or analytics, and no third-party network requests.

If you find any code path that deviates from this, please report it privately.

## Release artifacts

The macOS app is ad-hoc signed (`codesign --sign -`). It is built locally from
source by `scripts/install.sh`, or downloaded from this repository's GitHub
Releases (`OpenCodeUsage-macOS-universal.zip`).
