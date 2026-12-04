# claude-usage-menubar

[![tests](https://github.com/ososos888/claude-usage-menubar/actions/workflows/tests.yml/badge.svg)](https://github.com/ososos888/claude-usage-menubar/actions/workflows/tests.yml)

A tiny native macOS menu bar app that always shows your Claude subscription (Pro/Max/Team) usage — and your OpenAI Codex usage next to it when you're signed in to both. No more opening Settings → Usage every time — see your session/weekly usage and the time left until reset at a glance.

<p align="center">
  <img src="docs/preview.svg" width="620" alt="Menu bar showing 'C 14% ⏳3:58 · X 83% ⏳2:47', each on a weekly-usage band with a small ▼ marking the point in the week and an animated neon line under each provider in use (Codex's flowing faster), above an open dropdown with Claude and Codex side by side: a trend chart, pace bars and readings for each">
</p>

```
s14% · w25% · ⏳3:58
```

`s` = session (5-hour rolling), `w` = weekly, `⏳` = time left until the session resets, as `h:mm`. Click it for the details dropdown:

```
CLAUDE
Session      14%        0.7× pace · 3h 58m
[██▏      |                              ]
     1h      2h      3h      4h      5h
at this pace: ~68% by reset
Weekly       25%        0.7× pace · 4d 14h
[████▌       |                           ]
at this pace: ~72% by reset
Fable         0%
updated 14:12
─────────────
Refresh now
Copy status
Open usage page
─────────────
✓ Animations
  Compact (session only)
  Panel style           ▸
  Usage alerts          ▸
✓ Start at login
─────────────
Check for Updates…
About (v1.9.2)
Quit
```

Signed in to the [Codex CLI](https://developers.openai.com/codex/cli/) as well, both are shown — session usage and time left for each, tagged `C` for Claude and `X` for Codex:

```
C 14% ⏳3:58 · X 83% ⏳2:47
```

```
CLAUDE                          │ CODEX
[trend chart]                   │ [trend chart]
Session  14%  0.7× pace · 3h58m │ Session  83%  1.9× pace · 2h47m
[██▏   |                      ] │ [████████████|███▋            ]
Weekly   25%  0.7× pace · 4d14h │ Weekly   33%  1.8× pace · 5d17h
[████▌     |                  ] │ [██|██▌                       ]
Fable     0%                    │ Plan   plus   2 resets available
updated 14:12                   │ updated 14:12
─────────────
Enlarge graph
─────────────
Refresh now
Copy status
Open usage page        ▸
─────────────
✓ Animations
  Compact (session only)
  Menu bar              ▸
  Panel style           ▸
  Trend chart           ▸
  Usage alerts          ▸
✓ Start at login
─────────────
Check for Updates…
About (v1.9.2)
Quit
```

In the two-provider bar each provider's weekly usage is drawn rather than written: its figures sit on a **weekly band** filled to the weekly percentage — four percentages plus two clocks is more width than a menu bar should take. Nothing changes if you don't use Codex: no CLI, or signed out, and the widget stays exactly as it was.

Three things on the bar, all drawn outside the figures so they never cover a number:

- **Weekly band** — deep orange for Claude, deep blue for Codex, split into seven daily cells and filled to the weekly percentage. Figures over the fill turn white; the empty track is neutral grey, so the band stays visible over any wallpaper.
- **▼ now** — a small marker above the band at how far through the weekly window you are. Fill past the marker means you're ahead of an even pace. A rolling limit with no reset boundary gets no marker.
- **In-use line** — while a provider's usage is climbing, a neon line (orange for Claude, cyan for Codex) runs under its band with a soft gap flowing through it. Its speed follows the usage slope over the last 10 minutes: slow when usage barely moves, faster as it climbs (0.5×–3×). It turns off after 5 minutes without a rise. The motion is a Core Animation animation that runs in the system compositor, so the app itself stays under 1% CPU while it plays.

No third-party app like SwiftBar required. Because it only reads a local file, it triggers virtually no macOS permission prompts.

Extras (all lightweight, from the menu):

- **Usage trend** — a mini line chart of the current window's usage at the top of the dropdown; resets when the window does. Both axes are fixed — the whole measured window across, the full 0–100% budget up (gridlines every 25%) — so the shape is comparable between windows. The x-axis follows the window the plan actually meters: `0h…5h` for a 5-hour window, `0d…7d` for a weekly one. A dashed **even-pace** diagonal (0% at the start → 100% at the reset) shows whether you're on track: below it the budget lasts the window, above it it runs out early.
- **Limits without a boundary** — some limits roll rather than reset: Codex reports `resetsAt` as the moment the oldest counted usage ages out, so a weekly limit with little usage keeps answering "now + 7 days". There is no window start to count from, so the chart pins its right edge to the present and the axis counts down (`7d … 1d … now`), the even-pace diagonal is dropped (nothing to climb towards), and usage is drawn as reported rather than held at its running peak — over a week, a drop is real roll-off, not noise.
- **Side-by-side panels** — the dropdown lays the providers out as columns (header, chart, bars, rows), so Claude and Codex can be compared line by line instead of scrolled past.
- **Pace bars** — each window as a bar whose fill is split per hour (session) or per day (week), so a wide segment is a steep stretch; a `|` marks even pace, the trailing `0.7× pace` is coloured green / orange / red, and a line underneath projects where the pace leads (`at this pace: out ~14:39`, or `~68% by reset`). **Panel style** picks trend chart, pace bars, or both.
- **Enlarge** — click the trend chart (or "Enlarge graph") to open a larger floating window.
- **Codex alongside Claude** — when the Codex CLI is installed and signed in, whatever rate-limit windows its plan meters are collected and shown next to Claude's, with their own trend chart, alerts, and usage-page link. Plans differ: some meter a rolling 5-hour window plus a weekly one, others only a weekly one. The app reads the window length from the payload and follows it — the row is labeled `Session` or `Weekly` accordingly, an unmetered window gets no row at all, and the chart's x-axis switches between hours and days.
- **Display options** — **Menu bar** picks which providers reach the bar (Claude + Codex / Claude only / Codex only); **Panel style** picks chart, pace bars, or both; **Trend chart** picks how the charts are drawn (two stacked charts / one overlaid chart with a legend / one provider only / off). Both are persisted, and the two-provider entries appear only once Codex is readable. Overlaying needs a shared x-axis, so providers measuring windows of different lengths (a 5-hour one against a weekly one) get a chart each regardless — squeezing a 5-hour line into the first 3% of a weekly plot would show nothing.
- **Provider colors** — Claude is orange, Codex is blue, wherever the two appear together: the `C` / `X` tags and weekly bands on the menu bar and the trend lines (and their legend) in the dropdown. Each hue has a darker shade for light appearance and a lighter one for dark.
- **Per-item colors** — session %, weekly %, and time-left are each colored by their own state (session/weekly: 60%+ orange, 80%+ red; time: orange within 60 min of reset, red within 15 min).
- **Tooltip** — hover the icon for the full breakdown without clicking.
- **Copy status** — copies exactly what the menu bar reads, so a pasted status always matches the screen (`s14% · w25% · 3:58`, or `C 14% 3:58 · X 83% 2:47` with both providers).
- **Usage alerts** — opt-in macOS notification when session or weekly crosses a chosen threshold (70 / 80 / 90%), plus a note when a session resets.
- **Compact mode** — show only the session item to save menu bar width.
- **Stale indicator** — if the collector stops updating (or its last run failed), the text dims and shows ⚠ instead of passing old numbers off as current.
- **Signed-out handling** — if Claude Code is signed out, usage can't be read at all, so the menu bar says **⚠ Sign in**, the dropdown offers "Sign in to Claude…" (opens a Terminal running `claude auth login`), and you get one notification — not a stream of them.
- **Start at login** — toggle auto-start (backed by the launchd agent).
- **Check for updates** — compares against the latest GitHub release; if newer, one click opens a Terminal that pulls the latest source and rebuilds (the app restarts itself).
- **About** — opens the project page and shows the version.
- **VoiceOver** — the icon exposes the full status as an accessibility label.

## How it works

```
launchd (1 min)   collect.sh               usage.json           ClaudeUsageBar.app (30s refresh)
   ───────────▶  parse /usage & normalize  ──▶ ~/.claude-usage/ ──▶ menu bar + dropdown
   ───────────▶  collect-codex.sh          ──▶ codex-usage.json ──▶
                 app-server rate limits
```

- **Claude data source**: Claude Code's `claude -p "/usage" --output-format json --no-session-persistence`. This slash command is handled locally, so it **costs zero tokens/usage** (`num_turns: 0`, `output_tokens: 0`), and the flag keeps a once-a-minute collection from leaving ~1,440 throwaway session transcripts a day under `~/.claude/projects/`.
- **Codex data source**: the Codex CLI's app-server, asked over JSON-RPC on stdio for `account/rateLimits/read` — the same rate-limit snapshot the Codex TUI's `/status` renders. It returns `primary` (the rolling 5-hour window) and `secondary` (the weekly one) as `usedPercent` + `resetsAt` + `windowDurationMins`. No thread and no turn is ever started, so it **costs zero tokens** and, unlike `codex exec`, leaves nothing behind under `~/.codex/sessions`. One collection takes ~1.5 s.
- **Why a daemon + cache**: calling `claude` on every render would be slow. A background daemon collects once a minute into a JSON cache, and the app just reads that file for an instant, stable display.
- **Time left** is accurate to the minute: both collectors store reset times as absolute epochs (Codex's API returns one directly), and the app recomputes remaining time on every render. The menu bar shows it as a clock — `3:58` — because two providers side by side have to earn every character; a window measured in days reads `6d21h` instead.
- **Signed out is detected, not guessed**: signed out, `claude -p "/usage"` still exits 0 and just prints no numbers, so the collector checks the credential store (and `claude auth status --json`) to tell "signed out" apart from "format changed". Freshness is tracked with `collected_at` — the last *successful* collection — so a failing collector can never make old numbers look live.
- **Codex is optional, and silent when absent**: no CLI (`not_installed`) or nobody signed in (`logged_out`) simply hides the Codex half — no warning, no notification, no second sign-in nag. Its collector checks for `~/.codex/auth.json` before spawning anything, so a Mac without Codex doesn't start a process every minute. A *transient* failure behaves like Claude's: the last good values stay, marked stale.
- The web app, desktop app, and Claude Code **share the same usage pool**, so reading one source (Claude Code) reflects total usage.

## Requirements

- macOS 12+
- [Claude Code](https://claude.com/claude-code) — signed in with a subscription account (a subscription login session, not an API key)
- [`jq`](https://jqlang.github.io/jq/) — `brew install jq`
- *(optional)* [Codex CLI](https://developers.openai.com/codex/cli/) 0.150+ signed in with `codex login` — only needed for the Codex half; without it the widget is Claude-only
- Swift compiler — `xcode-select --install` (Command Line Tools)

## Install

```bash
git clone https://github.com/ososos888/claude-usage-menubar.git
cd claude-usage-menubar
./install.sh
```

`install.sh` registers the collector daemons and builds/installs the menu bar app with auto-start. When it's done, the menu bar shows `s..% · w..% · ⏳..` (or `C ..% ⏳.. · X ..% ⏳..` once Codex is signed in too).

## Layout

| Path | Role |
|---|---|
| `collect.sh` | Parses `/usage` output into `~/.claude-usage/usage.json` (including reset epochs). Keeps the last good values on failure and records *why* it failed (`logged_out`, `auth_expired`, `no_numbers`, …) |
| `collect-codex.sh` | Same contract for Codex: asks the Codex app-server for `account/rateLimits/read` and writes `~/.claude-usage/codex-usage.json`. Uses the same key names, so one parser reads both providers |
| `launchd/com.user.claude-usage.plist` | launchd agent. Runs `collect.sh` every minute; starts at login |
| `launchd/com.user.codex-usage.plist` | launchd agent for `collect-codex.sh`. Installed always; exits immediately when Codex isn't there |
| `standalone/*.swift` | App source, split by concern: `UsageLogic.swift` (pure logic), `HourglassIcon.swift` (icon drawing), `WeeklyBandImage.swift` (weekly band, ▼ marker), `InUseLineView.swift` (the animated in-use line), `SparkChartView.swift` (trend chart), `UsagePanelView.swift` (dropdown panels and pace bars), `AppDelegate.swift` (controller), `main.swift` (entry) |
| `standalone/build.sh` | Compiles `standalone/*.swift` → `~/Applications/ClaudeUsageBar.app` → registers launchd auto-start |
| `tests/run.sh` | Unit tests for the pure logic (plain `swiftc`, no XCTest/SPM) |
| `uninstall.sh` | Removes the agents, app, and data dir (guarded; supports `--dry-run` / `-y`) |
| `update.command` | Double-clickable updater (`git pull`, refresh the installed collector, rebuild the app); also used by in-app "Check for Updates" |
| `swiftbar/claude_usage.1m.sh` | (Optional) plugin alternative if you prefer SwiftBar |

## Customizing

- **Collection interval**: `StartInterval` (seconds) in `launchd/com.user.claude-usage.plist` and `launchd/com.user.codex-usage.plist`. Default 60.
- **Display refresh**: the `Timer` interval in `AppDelegate.swift` (default 30s).
- **Color thresholds**: `level(forPct:)` and `timeLevel(_:)` in `UsageLogic.swift`. Each item is colored independently — session % and weekly % at 60%+ orange / 80%+ red; time-left at ≤60 min orange / ≤15 min red.
- **Provider colors**: `claudeInk` / `codexInk` in `AppDelegate.swift`, each a light/dark pair. They drive both the menu bar tags and the chart lines, so changing one changes both. The weekly band fill is `claudeBandFill` / `codexBandFill`, and the in-use line `claudeLine` / `codexLine`.
- **In-use line speed**: `shimmerSpeed(pace:)` and `usagePaceLookback` in `UsageLogic.swift` (0.5× + pace, capped at 3×, over the last 10 minutes); the base pass length is `shimmerPeriod` in `AppDelegate.swift` (2 s).
- **Provider tags**: `Provider.tag` in `UsageLogic.swift` (`C` / `X`), used only in the two-provider bar.
- **Animations**: toggle from the menu ("Animations", persisted across launches). When on, the icon is a drawn hourglass whose sand tracks session time left (stepped ~hourly), spins while a session is resetting, flips one full turn when you hit "Refresh now", and the text pulses when a percentage changes. When on, the in-use line also flows under the weekly band of a provider in use. When off, a plain ⏳/↻ emoji with no motion. A status item has exactly one image slot, so with both providers on the bar the hourglass is drawn **inline in the title** instead — smaller, since it shares the line with text — which is how each provider gets its own. The reset spinner and the refresh flip need the image slot, so they run only in single-provider mode; a resetting provider is marked `↻` instead.

After editing, run `./standalone/build.sh` to rebuild and apply immediately.

## Tests

The pure logic (JSON parsing for both providers, menu bar and tooltip rendering,
remaining-time formatting, color thresholds, version compare, staleness) lives in
`standalone/UsageLogic.swift` and is covered by unit tests:

```bash
./tests/run.sh
```

It compiles the logic with plain `swiftc` (no XCTest/SPM) and exits non-zero on failure.

## Uninstall

```bash
./uninstall.sh              # asks for confirmation, then removes everything
./uninstall.sh --dry-run    # show exactly what would be removed, change nothing
./uninstall.sh -y           # skip the confirmation prompt
```

It removes only what this project creates — the three launchd agents, `~/Applications/ClaudeUsageBar.app`, and `~/.claude-usage` — and never touches SwiftBar. Prefer to do it by hand? The equivalent commands:

```bash
launchctl unload ~/Library/LaunchAgents/com.ososos888.claudeusagebar.plist
launchctl unload ~/Library/LaunchAgents/com.user.claude-usage.plist
launchctl unload ~/Library/LaunchAgents/com.user.codex-usage.plist
rm ~/Library/LaunchAgents/com.ososos888.claudeusagebar.plist
rm ~/Library/LaunchAgents/com.user.claude-usage.plist
rm ~/Library/LaunchAgents/com.user.codex-usage.plist
rm -rf ~/Applications/ClaudeUsageBar.app ~/.claude-usage
```

## Notes

- Parsing `/usage` output is an **unofficial path**. If Anthropic changes the output format, update the parser in `collect.sh` (the app then shows `Claude --`).
- The Codex app-server protocol is marked **experimental** by the CLI, so `account/rateLimits/read` may be renamed or reshaped by a Codex release. When that happens the collector writes `no_numbers` or `rpc_error`, the Codex half disappears, and the Claude half is unaffected — the fix is in `collect-codex.sh`.
- To read subscription usage, `claude` must be authenticated with a **subscription login session**. If it's authenticated via `ANTHROPIC_API_KEY`, it bills against the API and behaves differently.
- On the Team plan, limits are **per member**; this widget reflects the currently signed-in account.

## Versioning

This project follows [Semantic Versioning](https://semver.org/). See [CHANGELOG.md](CHANGELOG.md). Current version: **1.9.2**. Release notes for each version are on the [Releases](https://github.com/ososos888/claude-usage-menubar/releases) page.

## License

MIT
