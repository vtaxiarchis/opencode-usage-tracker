# OpenCode Usage Tracker

Track the usage in your [OpenCode Console](https://opencode.ai/console/) — spend, requests, tokens, per-model and per-day breakdowns — and see the organization your OpenCode account belongs to.

Two pieces, both reading the account you already signed in to with `opencode auth login` → **OpenCode**. No API key to create or paste.

| Piece | What it gives you |
| --- | --- |
| **macOS menu bar app** (`macos/`) | Live Go allowances, today / 7-day / 30-day spend, top models, budgets. |
| **OpenCode plugin** (`index.ts`) | A `console_usage` tool and a `/usage` command inside OpenCode. |

The macOS app is optional. Both parts use the same data source and cache.

---

## macOS menu bar app

A small native SwiftUI app. It lives in the menu bar, refreshes in the background, and opens the Console when you need more detail.

### Build and install

Requires the Swift toolchain (Xcode or Command Line Tools). Tested with Swift 6.4 on macOS 26/27.

```bash
./macos/install.sh          # builds and copies to ~/Applications/OpenCodeUsage.app
open ~/Applications/OpenCodeUsage.app
```

`./macos/build.sh` builds only, producing `macos/build/OpenCodeUsage.app`.

To start it at login: open **System Settings → General → Login Items** and add `OpenCodeUsage.app`.

### What it shows

Click the menu bar item to see:

- **Organization** and the signed-in account (email + role).
- **Monthly allowance** — the headline percentage with a progress bar and reset time.
- **OpenCode Go allowance** — the smaller rolling 5-hour and weekly meters underneath.
- **Budgets**, when the workspace has them.
- **Today / 7 days / 30 days** — spend, requests, and tokens.
- **Daily spend chart** — the last 14 days stacked by model, with a legend.
- **Top models by cost** over the last 30 days.

Use the controls at the bottom to set the menu bar readout in two steps:

- **Period** — Daily, Weekly, or Monthly spending.
- **Unit** — `$` for dollars, or `%` for how much of the Go allowance is used.

So `Monthly · $` shows the 30-day spend (for example `$12.34`), while `Monthly · %` shows the monthly Go allowance (for example `48%`). Daily percentages use Go's rolling 5-hour window, since that is the shortest allowance window Go reports; weekly and monthly percentages use their own windows. Percentages show `—` when OpenCode is not running, because the Go meters are read from the local service.

In `%` mode the menu bar item's icon is the OpenCode mark, with its inner square filled from the bottom up to the same percentage. In `$` mode the mark is shown as an outline, so the number is not paired with a gauge.

The same row also has the refresh interval (1, 5, 15, or 30 minutes) and the appearance (System, Light, or Dark). The controls draw their own labels in the panel palette, so they stay readable even when the panel mode differs from the menu bar mode.

The panel follows opencode.ai's palette in both modes. Light uses `#fbfbfb` background, `#ffffff` cards, `#161616` text, `#5c5c5c` secondary text, and `#3b5cf6` links. Dark uses `#0c0c0c` background, `#161616` cards, `#fafafa` text, `#8f8f8f` secondary text, `#6b8fff` links, and the Go allowance color `#a7bfd6`. Warning and danger states use the Console's yellow and red tokens in both modes. The chart series come from the site's blue, purple, cyan, green, and yellow scales.

The panel header, menu bar item, and app icon all use the OpenCode mark. The icon is generated from the favicon geometry by `macos/scripts/make-icon.swift` into `macos/Resources/AppIcon.icns`; `build.sh` regenerates it when the script changes.

### Command line

```bash
~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --selftest   # print a data summary and exit
~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --help
```

`--selftest` is handy for checking sign-in and network access without opening the UI.

---

## OpenCode plugin

### Install

The plugin is a local plugin, discovered from `~/.config/opencode/plugins/`. Link this repository in place:

```bash
mkdir -p ~/.config/opencode/plugins
ln -sfn "$PWD" ~/.config/opencode/plugins/opencode-usage-tracker
```

Then reload OpenCode (`/reload`) or restart it.

### Use

- Ask the model to run the tool:

  ```
  console_usage with range "7d" (or "30d", "90d") and refresh true/false
  ```

  In Code Mode this is `tools.console.usage({ range: "7d" })`.

- Or run the slash command in a session:

  ```
  /usage
  /usage 30d
  ```

The report contains the organization, signed-in member and role, totals, per-day and per-model breakdowns, and per-member totals when the workspace has more than one member. Responses are cached for five minutes; pass `refresh: true` to bypass the cache.

---

## How it works

### Authentication

Both pieces read the OpenCode sign-in credential:

- The plugin asks the OpenCode integration layer for the active `opencode` connection and resolves the credential, so token refresh is handled by OpenCode.
- The app reads the same credential from `~/.local/share/opencode/opencode.db` (read-only) and uses the OAuth access token as a Console session bearer token.

If neither finds a credential, sign in again:

```bash
opencode auth login    # choose OpenCode
```

### Console API

Base URL: `https://opencode.ai/console/api/v2`

| Endpoint | Used for |
| --- | --- |
| `GET /me` | Workspace (organization) id/name, signed-in member, effective role |
| `GET /usage/export?range=7d\|30d\|90d` | CSV usage export |

The CSV columns are `day, user_type, user_id, user_name, provider, model, requests, input_tokens, output_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, cost_micro_cents, cost_usd`.

Usage export requires an owner or admin role, or an API key with Usage › Read. Errors are reported with a hint instead of failing silently.

### Go allowances and budgets

The menu bar meters come from the local OpenCode service:

```
GET http://127.0.0.1:<port>/api/experimental/usage/limits
```

The app finds the service URL and password in `~/.local/state/opencode/service.json` (falling back to `~/.config/opencode/service.json`) and authenticates with HTTP Basic auth. If OpenCode is not running, the meters are hidden and the rest of the app still works.

### Credentials and privacy

- Nothing is stored by this project. Both pieces reuse the credential OpenCode already saved and never write it anywhere.
- The token is sent only to `https://opencode.ai/console/api/v2` as a bearer token; the local service password is sent only to `http://127.0.0.1:<port>`.
- The macOS app queries the credential database read-only via `sqlite3 -readonly`, or uses `OPENCODE_API_KEY` if set.
- No telemetry, analytics, or third-party requests. The only network calls are to opencode.ai and, for the app, the local OpenCode service.
- The app is ad-hoc signed and built locally from source; no prebuilt binaries are distributed.

See [SECURITY.md](SECURITY.md) for the vulnerability reporting process.

---

## Troubleshooting

- **"No OpenCode account is connected"** — run `opencode auth login` and choose OpenCode.
- **HTTP 401** — the sign-in token is no longer valid. Sign in again; the plugin refreshes automatically after that.
- **HTTP 403** — the account cannot read workspace usage. You need owner/admin, or an API key with Usage › Read.
- **Go meters missing** — OpenCode is not running locally, or the service file is not readable.
- **Menu bar shows the organization name instead of a number** — there was a usage fetch error; open the menu to read the message.
- **Text looks wrong in the panel** — check the palette without opening the menu:

  ```bash
  ~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --snapshot /tmp/panel
  ```

  That writes `/tmp/panel-light.png` and `/tmp/panel-dark.png` using the same views as the menu. The app never changes the global app appearance, so the status bar label always follows the real menu bar.

---

## Repository layout

```
index.ts                     OpenCode server plugin (tool + /usage command)
macos/
  Package.swift              SwiftPM manifest
  Sources/OpenCodeUsage/
    main.swift               Entry point, --selftest, --snapshot
    App.swift                MenuBarExtra scene
    Views.swift              Menu content and daily chart
    UsageStore.swift         Refresh loop and menu bar formatting
    OpenCodeClient.swift     Credential, Console API, CSV, local limits
    Models.swift             Data models and formatting
    Theme.swift              opencode.ai light/dark palette
  Info.plist                 App bundle metadata (including the app icon)
  Resources/AppIcon.icns     Generated app icon
  scripts/make-icon.swift    Renders AppIcon.icns from the OpenCode mark
  build.sh                   Build OpenCodeUsage.app
  install.sh                 Build and install to ~/Applications
LICENSE                      MIT license
SECURITY.md                  Vulnerability reporting and credential handling
```

## Disclaimer

This is an unofficial, community project. It is not affiliated with, endorsed
by, or supported by OpenCode or Anomaly. OpenCode and its logo are the property
of their respective owners. The app and plugin use the Console API and local
OpenCode files, which may change at any time and break this project.

## License

[MIT](LICENSE) © Vaios Taxiarchis
