# <img src="docs/logo.png" width="32" height="32" align="absmiddle" alt=""> OpenCode Usage Tracker

> Native macOS menu bar app and OpenCode plugin that track your
> [OpenCode Console](https://opencode.ai/console/) usage — spend, requests,
> tokens, per-model and per-day breakdowns — and show the organization your
> OpenCode account belongs to.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
[![CI](https://github.com/vtaxiarchis/opencode-usage-tracker/actions/workflows/ci.yml/badge.svg)](https://github.com/vtaxiarchis/opencode-usage-tracker/actions/workflows/ci.yml)

Two pieces, both reading the account you already signed in to with
`opencode auth login` → **OpenCode**. No API key to create or paste.

| Piece | What it gives you |
| --- | --- |
| **OpenCode plugin** (`adapters/opencode/opencode-usage-tracker/`) | A `console_usage` tool and a `/usage` command inside OpenCode. |
| **macOS menu bar app** (`Sources/`) | Live Go allowances, today / 7-day / 30-day spend, top models, budgets. |

The macOS app is optional.

<p align="center">
  <img src="docs/panel-light.png" alt="OpenCode Usage panel in light mode" width="310">
  &nbsp;&nbsp;
  <img src="docs/panel-dark.png" alt="OpenCode Usage panel in dark mode" width="310">
  <br>
  <sub><b>The panel</b> — light and dark, matching opencode.ai's palette</sub>
</p>

---

## Contents

- [What it does](#what-it-does)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [The menu bar](#the-menu-bar)
- [The panel](#the-panel)
- [Allowance alerts](#allowance-alerts)
- [OpenCode plugin](#opencode-plugin)
- [How it works](#how-it-works)
- [Privacy & security](#privacy--security)
- [Troubleshooting](#troubleshooting)
- [Building from source](#building-from-source)
- [Repository layout](#repository-layout)
- [Disclaimer](#disclaimer)
- [License](#license)

---

## What it does

- **Menu bar readout** — your choice of **Daily / Weekly / Monthly** spend,
  shown in **dollars** or as **percent**. Percent uses a matching Console
  budget when defined, otherwise the Go allowance. In `%` mode the OpenCode
  mark next to the number fills up like a gauge.
- **Monthly Go allowance hero** — the headline percentage with a progress bar
  and reset time.
- **Go meters** — the smaller rolling 5-hour and weekly meters underneath.
- **Budgets** — each with a progress bar, percent used, and reset countdown, when the workspace has them.
- **Today / 7 days / 30 days** — spend, requests, and tokens.
- **Daily spend chart** — 14 or 30 days stacked by model, with a legend and a
  hover tooltip that follows the cursor and shows that day's per-model and total cost.
- **Top models by cost** over the last 30 days.
- **Instant open** — the last successful snapshot is cached locally, so the
  menu bar and panel render immediately while a refresh runs in the background.
- **Allowance alerts** — optional macOS notifications when any Go window
  crosses configurable thresholds (default 80%, 90%, 100%), and when a Console
  budget is reached, with a Settings **Send test** action and **Reset alerts**
  history control. Clicking an alert opens the Console.
- **Launch at login** — a `Login: on/off` toggle in the Settings popover, backed by `SMAppService`.
- **Update check** — silently compares the app version with the latest GitHub
  release once a day, with a **Check for updates** action in Settings. Shows
  **Update available** with a link to the release when newer, plus a small dot
  on the menu bar item and an independent **Update notifications** preference
  with its own notification permission prompt.
- **Same account** — both pieces reuse the `opencode auth login` credential and
  show the organization it belongs to. No separate API key.
- **Server plugin** — ask the model for usage or run `/usage` from any session.

---

## Requirements

- macOS **13+** (tested on macOS 27, Apple silicon)
- **Swift 5.9+** toolchain. The Xcode *Command Line Tools* are enough to build
  the app — no full Xcode needed:

  ```bash
  xcode-select --install   # if `swift --version` fails
  ```

- An OpenCode account signed in to the Console:

  ```bash
  opencode auth login      # choose OpenCode
  ```

---

## Quick start

**Homebrew** (installs the app):

```bash
brew tap vtaxiarchis/homebrew-opencode-usage-tracker
brew install --cask opencode-usage-tracker
```

or **download the app** from the
[latest release](https://github.com/vtaxiarchis/opencode-usage-tracker/releases/latest),
unzip it, and move `OpenCodeUsage.app` into `~/Applications`.

or **build from source** (builds the universal app, installs it to
`~/Applications`, and installs the plugin):

```bash
git clone https://github.com/vtaxiarchis/opencode-usage-tracker.git
cd opencode-usage-tracker
./scripts/install.sh
```

`./scripts/install.sh` does all of that in one go:

1. Builds `OpenCodeUsage.app` (arm64 + x86_64) and ad-hoc signs it.
2. Copies it to `~/Applications/OpenCodeUsage.app`.
3. Installs the OpenCode plugin into `~/.config/opencode/plugins/opencode-usage-tracker/`.
4. Launches the app — look for the OpenCode mark in your menu bar.

If you installed via Homebrew or a downloaded build, install the OpenCode
plugin (the `console_usage` tool and `/usage` command) separately:

```bash
git clone https://github.com/vtaxiarchis/opencode-usage-tracker.git
cd opencode-usage-tracker
./scripts/install-plugin.sh
```

The plugin lives under `~/.config/opencode/plugins/opencode-usage-tracker/`.
Restart any already-open OpenCode sessions (or run `/reload`) so they pick up
the plugin.

> The app is ad-hoc signed, so Gatekeeper prompts the first time you open it —
> right-click → **Open**. (Developer ID notarization is on the roadmap.)

To start the app at login, open the gear button in the panel header and set **Login: on** (macOS may ask
you to allow it under **System Settings → General → Login Items**).

---

## The menu bar

The menu bar item shows the OpenCode mark followed by the selected metric.

Use the controls at the bottom of the panel to set the readout in two steps:

- **Period** — `Daily`, `Weekly`, or `Monthly` spending.
- **Unit** — `$` for dollars, or `%` for how much of the Go allowance is used.

So `Monthly · $` shows the 30-day spend (for example `$12.34`), while
`Monthly · %` shows the monthly allowance (for example `48%`). When the
workspace defines a Console budget whose id matches the period (`daily`,
`weekly`, or `monthly`, or contains `day`/`week`/`month`), `%` uses
`spent / limit`. Budgets with arbitrary ids are matched by how far away
`resetsAt` is (≤36h daily, ≤8d weekly, ≤32d monthly). Otherwise `%` falls back
to the Go allowance (5-hour window for Daily, weekly and monthly windows for the
others). Percentages show `—` when neither is available.

In `%` mode the menu bar icon is the OpenCode mark with its inner square filled
from the bottom up to the same percentage. In `$` mode the mark is shown as an
outline, so the number is not paired with a gauge.

The gear button in the header opens a compact **Settings** popover with the
menu bar period, unit, and refresh interval (1, 5, 15, or 30 minutes), the
appearance (System, Light, or Dark), **Alerts: on/off** with a configurable
**Alert thresholds** field (comma-separated percentages 1–100), **Login:
on/off** for launch at login, and the update check (current version, **Update
notifications: Notify off/on**, **Check for updates** with
**Up to date**/failure feedback, or an **Update available** link opening the
release page). **Update notifications** is a separate opt-in from **Allowance
alerts**: turning it on requests macOS notification permission if needed and
posts one notification per new version found by the daily check (or immediately
if an update is already known). Notifications also have **Send test** and
**Reset alerts** actions. If the app was installed with Homebrew Cask, the update
section also offers **Upgrade via Homebrew**, which runs
`brew upgrade --cask opencode-usage-tracker` and then offers **Restart OpenCode
Usage** to switch to the upgraded bundle (with progress and failure details in
the popover). The panel footer stays slim: last refresh time, **Open Console**,
and **Quit**. While an update is pending, the menu bar item also shows a small
dot — clicking the dot opens the release page directly — and the daily check
posts one notification when **Update notifications** is on and permission is
granted. A small warning dot appears on the gear button when an alert or login
setting needs attention. The controls draw their own labels in the panel
palette, so they stay readable even when the panel mode differs from the menu
bar mode.

---

## The panel

Click the menu bar item to see:

- **Organization** and the signed-in account (email + role).
- **Monthly allowance** — the headline percentage with a progress bar and reset time.
- **OpenCode Go allowance** — the smaller rolling 5-hour and weekly meters underneath.
- **Budgets**, when the workspace has them.
- **Today / 7 days / 30 days** — spend, requests, and tokens.
- **Daily spend chart** — 14 or 30 days stacked by model, with a legend and a
  cursor-following hover tooltip showing per-model costs for the hovered day.
- **Top models by cost** over the last 30 days.

The panel opens immediately from the cached snapshot; a background refresh
replaces it when it finishes, and opening the panel again within 30 seconds
reuses the fresh data without another request. The reload button always forces
a fetch, and the app refreshes automatically when the Mac wakes from sleep.

The panel follows opencode.ai's palette in both modes. Light uses `#fbfbfb`
background, `#ffffff` cards, `#161616` text, `#5c5c5c` secondary text, and
`#3b5cf6` links. Dark uses `#0c0c0c` background, `#161616` cards, `#fafafa`
text, `#8f8f8f` secondary text, `#6b8fff` links, and the Go allowance color
`#a7bfd6`. Warning and danger states use the Console's yellow and red tokens in
both modes. The chart series come from the site's blue, purple, cyan, green,
and yellow scales.

The panel header, menu bar item, and app icon all use the OpenCode mark. The
icon is generated from the favicon geometry by `scripts/make-icon.swift` into
`Resources/AppIcon.icns`; `scripts/build.sh` regenerates it when the script
changes.

The screenshots above are rendered by the app itself from fictional demo data:

```bash
./scripts/build.sh >/dev/null
.build/release/OpenCodeUsage --snapshot docs/panel --demo
```

---

## Allowance alerts

Allowance alerts are macOS notifications that fire after each refresh when:

- A Go allowance window (5-hour, weekly, or monthly) crosses one of your
  configured thresholds (default **80%**, **90%**, **100%**; edit **Alert
  thresholds** in Settings and press Return or the check button to apply).
- A Console budget is reached (`spent >= limit`).

They are **off by default**. Turn them on with **Alerts: on** in the Settings
popover; macOS asks for notification permission the first time. If permission is
denied the switch stays off and the popover tells you to enable notifications for
**OpenCode Usage** in System Settings.

Each alert is delivered at most once per reset window, tracked by the window's
reset timestamp. When a week or month resets, its thresholds arm again. A jump
past several thresholds sends one notification for the highest one crossed
(for example 0% → 96% sends a single “at 96%” alert), and the app has to be
running to deliver notifications. Clicking an alert opens the workspace's
OpenCode Console page.

---

## OpenCode plugin

### Install

`./scripts/install.sh` installs the app and the plugin together. To install or
update only the plugin:

```bash
./scripts/install-plugin.sh
```

It copies `adapters/opencode/opencode-usage-tracker/index.ts` to
`~/.config/opencode/plugins/opencode-usage-tracker/index.ts`.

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

The report contains the organization, signed-in member and role, totals,
per-day and per-model breakdowns, and per-member totals when the workspace has
more than one member. Responses are cached for five minutes; pass
`refresh: true` to bypass the cache.

---

## How it works

### Authentication

Both pieces read the OpenCode sign-in credential:

- The plugin asks the OpenCode integration layer for the active `opencode`
  connection and resolves the credential, so token refresh is handled by
  OpenCode.
- The app reads the same credential from `~/.local/share/opencode/opencode.db`
  (read-only) and uses the OAuth access token as a Console session bearer token.
  It also accepts `OPENCODE_API_KEY` if set.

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

Usage export requires an owner or admin role, or an API key with Usage › Read.
Errors are reported with a hint instead of failing silently.

### Go allowances and budgets

The menu bar meters come from the local OpenCode service:

```
GET http://127.0.0.1:<port>/api/experimental/usage/limits
```

The app finds the service URL and password in
`~/.local/state/opencode/service.json` (falling back to
`~/.config/opencode/service.json`) and authenticates with HTTP Basic auth. If
OpenCode is not running, the meters are hidden and the rest of the app still
works.

---

## Privacy & security

- Nothing is stored by this project. Both pieces reuse the credential OpenCode
  already saved and never write it anywhere.
- The token is sent only to `https://opencode.ai/console/api/v2` as a bearer
  token; the local service password is sent only to `http://127.0.0.1:<port>`.
- The macOS app queries the credential database read-only via
  `sqlite3 -readonly`, or uses `OPENCODE_API_KEY` if set.
- No telemetry, analytics, or third-party requests. The only network calls are
  to opencode.ai, the GitHub Releases API for the daily update check, and, for
  the app, the local OpenCode service. Allowance alerts are local macOS
  notifications.
- The app caches its last successful usage snapshot (which includes the
  workspace name, account email, budgets, and usage rows) at
  `~/Library/Application Support/OpenCodeUsage/snapshot.json` with owner-only
  permissions so the panel can open instantly. `scripts/uninstall.sh` removes
  it.
- The app is ad-hoc signed (`codesign --sign -`), either built locally from
  source or downloaded from this repository's GitHub Releases.

See [SECURITY.md](SECURITY.md) for the vulnerability reporting process.

---

## Troubleshooting

- **"No OpenCode account is connected"** — run `opencode auth login` and choose OpenCode.
- **HTTP 401 / expired sign-in** — the sign-in token is no longer valid or has expired. Open OpenCode to refresh it (or run `opencode auth login`), then reload. The app checks the credential's expiry before calling the Console API and shows “Your OpenCode sign-in expired. Open OpenCode to refresh it…” while keeping the last cached usage rows visible; the plugin refreshes automatically through OpenCode.
- **HTTP 403** — the account cannot read workspace usage. You need owner/admin, or an API key with Usage › Read.
- **Go meters missing** — OpenCode is not running locally, or the service file is not readable.
- **Menu bar shows the organization name instead of a number** — there was a usage fetch error; open the menu to read the message.
- **Update available link** — the app checks GitHub Releases once a day after launch, and **Check for updates** in Settings forces a check with a visible result. The update link opens the release page; if GitHub's API is rate-limited or offline, the manual check reports that it couldn't check, while the daily check fails silently and keeps showing any update already known.
- **No allowance alerts** — open Settings (gear icon) and set **Alerts: on**, then allow notifications when macOS asks. If the permission was denied earlier, enable notifications for **OpenCode Usage** in **System Settings → Notifications**. Alerts are only delivered while the app is running.
- **No update notifications** — open Settings → Updates and set **Update notifications** to **Notify: on**, then allow notification permission if asked. This is separate from **Allowance alerts**. If denied earlier, enable notifications for **OpenCode Usage** in **System Settings → Notifications**.
- **Login: on shows a System Settings notice** — macOS has disabled the login item; open **System Settings → General → Login Items** and allow **OpenCode Usage**. The Settings popover picks up the change the next time you open the panel.
- **Text looks wrong in the panel** — check the palette without opening the menu:

  ```bash
  ~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --snapshot /tmp/panel
  ```

  That writes `/tmp/panel-light.png` and `/tmp/panel-dark.png` using the same
  views as the menu. The app never changes the global app appearance, so the
  status bar label always follows the real menu bar.

Run the health check:

```bash
./scripts/doctor.sh          # checks app, plugin, credential DB and service file
./scripts/doctor.sh --test   # also runs --selftest against the Console API
```

---

## Building from source

Requires the Swift toolchain (Xcode or Command Line Tools).

```bash
./scripts/install.sh            # build, install to ~/Applications, install plugin, launch
./scripts/build.sh              # build only; produces build/OpenCodeUsage.app
./scripts/install-plugin.sh     # install/update only the OpenCode plugin
./scripts/doctor.sh             # health check
./scripts/uninstall.sh          # remove the app, plugin and saved preferences
./scripts/release.sh            # build a universal zip, optionally sign/notarize
```

`scripts/release.sh` prints the exact `gh release create` and
`scripts/bump-cask.sh` commands. The
[Release workflow](.github/workflows/release.yml) builds the same artifact when
a `v*` tag is pushed. The Homebrew tap keeps itself in sync: a scheduled
workflow in
[`vtaxiarchis/homebrew-opencode-usage-tracker`](https://github.com/vtaxiarchis/homebrew-opencode-usage-tracker)
runs daily (and on manual dispatch), reads the latest release here, downloads
`OpenCodeUsage-macOS-universal.zip`, verifies its sha256, and commits the cask
update with the tap repository's own `GITHUB_TOKEN` — no cross-repository
secret or PAT is needed. To sync immediately instead of waiting for the daily
run:

```bash
gh workflow run sync-cask.yml -R vtaxiarchis/homebrew-opencode-usage-tracker
```

CI (`.github/workflows/ci.yml`) runs the unit tests and builds the universal
app on every push and pull request, caching `.build` between runs. It also
type-checks the OpenCode plugin against `@opencode/plugin` with `tsc --noEmit`
and runs `npm audit --audit-level=moderate` on Linux; run those checks locally
with:

```bash
cd adapters/opencode/opencode-usage-tracker
npm ci
npm run typecheck
npm audit --audit-level=moderate
```

The Swift tests use XCTest, so running `swift test` locally needs a full Xcode
install.

Dependabot checks the plugin's npm packages, the workflow actions, and
`Package.swift` weekly (`.github/dependabot.yml`). Its patch and minor PRs are
auto-merged once the required checks pass
(`.github/workflows/dependabot-automerge.yml`); major bumps stay open for
review. A weekly **Scheduled checks**
workflow (`.github/workflows/scheduled.yml`) reports outdated plugin
dependencies, audits them, type-checks against the latest
`@opencode/plugin`/TypeScript, and runs the macOS tests and universal build, so
drift is caught even when there are no pushes. Pull requests use
[`.github/pull_request_template.md`](.github/pull_request_template.md), and
`main` requires the type-check and macOS build checks before merging.

### Command line

```bash
~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --selftest   # print a data summary and exit
~/Applications/OpenCodeUsage.app/Contents/MacOS/OpenCodeUsage --help
```

`--selftest` is handy for checking sign-in and network access without opening
the UI.

---

## Repository layout

```
adapters/opencode/            OpenCode plugin (tool + /usage command)
Resources/                    Info.plist and generated AppIcon.icns
Sources/OpenCodeUsage/        macOS menu bar app
Sources/OpenCodeUsageCore/    Credentials, Console API, CSV parsing, models, formatting
Tests/OpenCodeUsageTests/     Unit tests for the core module
scripts/build.sh              Build universal OpenCodeUsage.app
scripts/install.sh            Build, install the app and plugin, and launch
scripts/install-plugin.sh     Install the OpenCode plugin
scripts/doctor.sh             Health check
scripts/uninstall.sh          Remove the app, plugin and preferences
scripts/release.sh            Build a distributable zip (optional signing/notarization)
scripts/bump-cask.sh          Update the Homebrew tap cask version and sha256
scripts/make-icon.swift       Renders Resources/AppIcon.icns from the OpenCode mark
docs/                         Logo and panel screenshots used in this README
.github/workflows/            CI, release, scheduled checks, and Dependabot auto-merge
LICENSE                       MIT license
SECURITY.md                   Vulnerability reporting and credential handling
```

## Disclaimer

This is an unofficial, community project. It is not affiliated with, endorsed
by, or supported by OpenCode or Anomaly. OpenCode and its logo are the property
of their respective owners. The app and plugin use the Console API and local
OpenCode files, which may change at any time and break this project.

## License

[MIT](LICENSE) © Vaios Taxiarchis
