# Changelog

All notable changes to this project are documented here. This project adheres to
[Semantic Versioning](https://semver.org/) and the format of
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.9.3] - 2026-12-15

### Fixed
- **Claude usage stopped updating with Claude Code 2.1.346.** `/usage` now prints elapsed
  info before the reset time (`5% used · 4h 7m of 5h · resets ...`, `2% used · day 2 of 7 ·
  resets ...`), so the reset patterns matched nothing. The empty reset string then made jq
  drop the whole object, `collect.sh` wrote an empty file and kept failing with
  `encode_empty`, and the menu bar held the last good reading. The patterns now skip anything
  between "used" and "resets", and an empty field is stored as `null` instead of emptying
  `usage.json`.

## [1.9.2] - 2026-12-04

### Changed
- **The in-use line is animated by Core Animation.** It used to be redrawn with the whole
  status item title 60 times a second, which cost a quarter of a CPU core while it played and
  stuttered when the Mac was busy. It is now its own layer under the band, animated in the
  render server: the app sits under 1% CPU while it flows. Speed changes keep the gap's phase.
- The `C` / `X` tag over an unfilled part of the band is drawn in the band's own colour (it
  turns white once the fill reaches it), instead of the lighter brand ink that disappeared on
  a menu bar tinted by a blue wallpaper.

### Fixed
- **The trend chart after a 5-hour reset.** Right after a reset `/usage` reports "0% used" with
  no reset time for a while; those readings were recorded into the window that had just
  ended and held at its peak, so the new session's line opened at the old high-water mark,
  pinned to the right edge of a chart for a window already over. A window whose reset time
  has passed is now closed, and a stale reading that still carries that time adds nothing.
- Codex's idle stretch before a window starts (its reset time slides with the clock until
  first use) no longer stays in the new window's history as a run of zeros piled at the left
  edge of the chart.

## [1.9.1] - 2026-12-04

### Changed
- The launchd agent plists moved from the repository root to `launchd/`. Installed agents
  are unaffected; `install.sh` and `update.command` read them from the new place.
- The README preview animates the in-use line (an SVG animation, so it plays on GitHub), with
  Codex's flowing faster than Claude's to show the speed following the usage slope. The
  weekly bands in it are as wide as the real ones.

## [1.9.0] - 2026-12-04

### Added
- **Weekly bands on the menu bar.** Each provider's figures sit on a band filled to its weekly
  usage, one cell per day: deep orange for Claude, deep blue for Codex, figures over the fill
  in white, and a neutral track so the band stays visible over a wallpaper of the same hue.
  Weekly usage is visible in the two-provider bar without spending width on more percentages.
- **A small ▼ above each band marks how far through the week now is.** Fill past it means
  usage is ahead of an even pace. A rolling limit, which has no reset to count towards, gets
  no marker.
- **An "in use" line.** While a provider's usage is rising, a neon line (orange / cyan) runs
  just under its band with a soft gap flowing through it, clear of the figures. Its speed
  follows the usage slope over the last 10 minutes, relative to the window (1.0 = the rate that
  uses the window up over its length, 20%/h on a 5-hour session): 0.5x + slope, from 0.5x when
  flat (4 s per pass) to 3x at 2.5 (50%/h on a 5-hour session). It stops 5 minutes after the
  last rise, and a restart picks the state back up from the saved trend.
- **The dropdown shows the providers side by side**, one column each (header, chart, bars,
  rows), so they can be compared line by line.
- **Pace bars.** Each window drawn as a bar whose fill is split per hour or per day, with an
  even-pace marker, a coloured pace ratio, and a projection (`at this pace: out ~14:39` /
  `~68% by reset`). **Panel style** picks chart, bars, or both.

### Changed
- Overlaying two providers falls back to a chart each when their windows differ in length.
  One shared x-axis cannot be true for both, and a 5-hour line drawn across a weekly domain
  collapses into the first few percent of the plot.

### Fixed
- **A rolling weekly limit put the whole trend line on the y-axis.** Codex reports `resetsAt`
  as the moment the oldest counted usage ages out, so a weekly limit with little usage answers
  "now + 7 days" and slides forward every collection. The chart anchored its x-axis to that,
  which put the window start at *now* and left every sample already recorded behind the left
  edge — 28 hours of readings rendered as a single dot at the origin. When the reset sits a
  full window away there is no boundary to anchor to, so the domain is pinned to the present
  and the axis counts down (`7d … 1d … now`). A real boundary is unaffected: Claude's session
  still reads `0h…5h` from its reset.
- **A weekly window no longer freezes at a high-water mark.** Usage samples were held at the
  running peak, on the assumption that a dip inside a window is roll-off noise. That holds for
  a 5-hour session; over a weekly limit usage genuinely ages out, so a real drop was never
  drawn. The hold now applies only to windows of 12 hours or less.
- The even-pace diagonal is hidden on a rolling limit: it reads "0% at the start → 100% at the
  reset", and there is no reset to climb towards — steady use there is a flat line.
- Overlaying two providers also requires that both count from the same place (a reset boundary,
  or the present), not just that their windows are the same length.
- **A Codex plan that meters only a weekly window is now read correctly.** The collector
  always mapped the API's `primary` window to "session" and `secondary` to "weekly", which
  held only for plans metering both. On a plan whose one window is weekly (`prolite`, where
  `secondary` is `null`) that produced a 7-day window labeled `Session`, a `Weekly ?%` row for
  a window nobody measures, and a chart axis of 169 hourly gridlines. Window names now follow
  the measured length, an unmetered window gets no row, and the single-provider bar tags a
  weekly-only plan `w` rather than `s`.
- **The trend chart x-axis follows the window**: hourly ticks for a 5-hour window (`0h…5h`),
  6- or 12-hourly for a day or two, daily for a week (`0d…7d`) — instead of one tick per hour
  whatever the span.
- **A long window is now sampled end to end.** History was recorded at most once every 50 s
  and capped at 600 points, so a 7-day window filled the cap in eight hours and the chart
  showed only its tail. The interval is now derived from the window length (~17 min for a
  week), with the cap left as the safety net it was meant to be.

## [1.8.1] - 2026-09-16

### Fixed
- **The Codex half could be clipped straight out of the menu bar.** With both providers the
  bar was wide enough that macOS dropped the overflowing part on a busy menu bar, so Codex
  simply wasn't there — while every other signal (collector, cache, trend recording) said it
  was working. The bar is now ~18% narrower (193 → 159 pt at the default menu bar font), from
  the clock-form time and the smaller inline hourglass below.

### Added
- **Provider colors: Claude orange, Codex blue.** They mark the `C` / `X` tags on the menu bar
  and the trend lines and legend in the dropdown, so the same hue always means the same
  product and two sets of figures are never confusable. Each is a light/dark pair, since both
  the menu bar and the menu follow the system appearance. Percentages keep their own
  warn/critical colors — only the tags are branded. The chart no longer borrows the system
  accent color, which could land on the same hue as the other provider.

### Changed
- **The menu bar time is now a clock: `4:53` instead of `4h53m`.** Two providers side by side
  made the old form wide enough that macOS clipped the status item, hiding the Codex half
  outright on a busy menu bar. Combined with a smaller inline hourglass, the two-provider bar
  is ~18% narrower (193 → 159 pt at the default menu bar font). Dropdown and tooltip keep the
  spelled-out `4h 53m left`, where there is room and it reads better.
- The inline hourglass (two-provider bar only) is drawn at 78% size, so it sits next to text
  rather than towering over it. The single-provider image-slot hourglass is unchanged.

## [1.8.0] - 2026-09-09

### Added
- **Codex usage next to Claude usage.** With the [Codex CLI](https://developers.openai.com/codex/cli/)
  installed and signed in, the menu bar shows session usage and time left for each provider —
  `C 14% ⏳3h58m · X 83% ⏳2h47m` — and the dropdown lists both under `CLAUDE` / `CODEX`
  headers, with Codex's plan and any available rate-limit resets. Weekly percentages move to
  the dropdown in the two-provider bar, since four percentages plus two clocks is more width
  than a menu bar should take.
  - **Source**: a new `collect-codex.sh` asks the Codex CLI's app-server for
    `account/rateLimits/read` over JSON-RPC on stdio — the snapshot behind the Codex TUI's
    `/status`, returning `primary` (rolling 5 h) and `secondary` (weekly) as
    `usedPercent` + `resetsAt` + `windowDurationMins`. No thread and no turn is started, so it
    **costs zero tokens** and, unlike `codex exec`, leaves nothing under `~/.codex/sessions`.
    One collection takes ~1.5 s, and its own launchd agent (`com.user.codex-usage`) runs it
    every minute.
  - Reset times arrive as absolute epochs, so there is no date-string parsing on this path.
  - The collector writes the same key names as `collect.sh`, so a single parser reads both
    providers, and the session window length is read from the payload instead of assumed.
- **A second trend chart.** Codex gets its own session-usage line, and a `Trend chart` submenu
  chooses how the two are drawn: **two stacked charts** (default), **one overlaid chart** with a
  legend, a single provider, or off. The x-axis is *hours since each provider's own reset*, so
  windows that started at different wall-clock times still line up by session progress and can
  be compared directly. The overlaid chart drops the area fill — two translucent areas stacked
  on each other read as a third colour and hide where the lines cross.
- **A `Menu bar` submenu** to pick which providers reach the bar (Claude + Codex / Claude only /
  Codex only). `Codex only` falls back to Claude when Codex has nothing to show, so the bar is
  never blank because a second CLI isn't signed in.
- Usage alerts, reset notifications, the tooltip, VoiceOver text, "Copy status", and
  "Open usage page" all cover both providers. Alerts are tracked per provider *and* metric, so
  a Claude alert can't suppress the Codex one; `Copy status` now copies exactly what the bar
  shows.

### Changed
- Menu bar and tooltip rendering moved out of `AppDelegate` into pure, unit-tested functions
  (`menuBarRender`, `detailLines`, `tooltipText` in `UsageLogic.swift`). The single-provider
  format is unchanged and pinned by tests.
- With both providers on the bar there is no drawn hourglass: a status item has one image slot,
  so it can only stand for one session window. Both providers use a plain ⏳ glyph instead, and
  a resetting provider is marked inline with `↻`. Single-provider mode keeps the hourglass, its
  reset spinner, and the refresh flip exactly as before.

### Notes
- **Codex is optional and silent when absent.** No CLI or nobody signed in hides the Codex half
  entirely — no warning, no notification, no second sign-in prompt — and the widget behaves
  exactly as it did before. Only Claude, which the widget is built around, still gets the
  signed-out call to action.
- The Codex app-server protocol is marked experimental by the CLI, so `account/rateLimits/read`
  may be renamed or reshaped by a Codex release. The collector then writes `no_numbers` or
  `rpc_error`, the Codex half disappears, and the Claude half is unaffected.
- `update.command` registers the Codex launchd agent on installations that predate it, so
  updating is enough — no reinstall needed.

## [1.7.0] - 2026-08-04

### Added
- Session trend chart draws an **even-pace reference line**: the diagonal from 0% at 0h to
  100% at 5h, i.e. spending the whole session budget at a constant rate. While the usage line
  stays below it you're on pace to last the window; crossing above it means the budget runs
  out before the reset. Dashed grey, drawn over the fill but under the usage line, and labeled
  "even pace" only in the enlarged view, where there's room. It's omitted when the real session
  window isn't known yet (the domain is inferred from samples then, so the slope would lie).

## [1.6.1] - 2026-08-04

### Fixed
- Collecting no longer leaves a session transcript behind every run. `claude -p "/usage"`
  saved a resumable session each time, so once-a-minute collection wrote ~1,440 files
  (~4 MB) a day into `~/.claude/projects/`, none of which anyone would ever resume. The
  collector now passes `--no-session-persistence`, and retries without it if the installed
  CLI doesn't recognize the flag, so an older Claude Code can't break collection. (The
  v1.6.0 spinner bug made this far worse — its 5-second poll loop could write a dozen files
  a minute, which is how ~73k of them accumulated.)
- `update.command` — and therefore the in-app "Check for Updates" — now also refreshes
  `~/.claude-usage/collect.sh`. It previously only rebuilt the app, which meant **every
  collector fix since the original install silently never reached the running collector**,
  including v1.6.0's signed-out detection. It also reloads the launchd agent when the
  collection schedule changes.

## [1.6.0] - 2026-08-03

### Fixed
- **Signed out of Claude Code, the hourglass used to spin on "resetting" forever.** Signed
  out, `claude -p "/usage"` still exits 0 and simply prints no usage numbers, so the
  collector kept the previous values and only refreshed `checked_at`. Two things followed:
  the staleness check (which reads `checked_at`) never fired, so the menu bar showed old
  figures as if they were live; and the preserved reset time eventually elapsed, which reads
  as a reset — spinning the icon indefinitely and re-running the collector every 5 seconds.
  Freshness is now judged on `collected_at` (the last *successful* collection), and the reset
  animation, the fast polling, and trend recording are all gated on collection succeeding.

### Added
- Signed-out state is now detected and surfaced instead of being silently wrong:
  - the menu bar becomes a red **⚠ Sign in** instead of showing unrefreshable numbers;
  - the dropdown leads with **Sign in to Claude…**, which opens a Terminal window running
    `claude auth login` and re-collects a few times afterwards, so the menu bar recovers
    without waiting for the next launchd tick;
  - a notification fires **once per signed-out episode** (re-armed only after usage is
    readable again), since this is the one failure that can't clear up on its own.
- The collector distinguishes `logged_out` (no credentials, or `claude auth status` says so)
  from `auth_expired` (credentials present but `/usage` produced nothing) and `no_numbers`
  (output present but unparsable — our bug to fix). It probes the credential store before
  spawning the CLI, so a signed-out Mac stops starting a `claude` process every minute.

### Changed
- Session trend chart y-axis is now the fixed **0–100% budget with solid gridlines every
  25%**, instead of auto-scaling to the session's peak. Auto-scaling made 4% of the budget
  fill the whole chart; a fixed axis means the line's height means the same thing every
  session, at the cost of looking reassuringly flat on a light day.

## [1.5.0] - 2026-07-28

### Added
- Enlarge the session trend chart: click the mini chart in the dropdown (or the new
  "Enlarge graph" menu item) to open a larger floating window with the same chart. The
  chart's fonts and strokes scale with the view size, so it's crisp at either size.

## [1.4.4] - 2026-07-28

### Changed
- Session trend chart x-axis is now the fixed 5-hour session window, labeled from the reset
  forward (`0h · 1h · 2h · 3h · 4h · 5h`) instead of relative-to-now (`-3h … now`). The
  measured data fills its portion; the rest of the window stays blank.

## [1.4.3] - 2026-07-28

### Changed
- Session trend chart: the x-axis now spans the full session window (reset → now), and the
  line covers only actually-measured samples — the unmeasured early part (before recording
  started) is left blank instead of interpolating a fake 0% start. Better empty than wrong.

### Fixed
- Robust per-session cleanup so stale data can't pile up: history is fully wiped on each
  reset, points older than the current window are pruned on every update (covers a missed
  reset), and corrupt/out-of-range points are dropped on load.

## [1.4.2] - 2026-07-28

### Changed
- Session trend chart is now **cumulative since reset**: it only rises (or stays flat) and
  resets to 0 at each session reset. It previously plotted the raw rolling-window %, which
  can dip as old usage ages out; the chart now holds the running peak within a window
  (matching "usage since reset can't go down"). Existing history is migrated on load.

## [1.4.1] - 2026-07-28

### Changed
- Session trend chart now has an x-axis: the line is plotted against real time, with dotted
  vertical gridlines and labels at round intervals (e.g. -3h / -2h / -1h / now).

## [1.4.0] - 2026-07-28

### Added
- Session usage trend: a mini line/area chart of the current session's usage over time at
  the top of the dropdown, resetting with each session window. Sampled ~once per minute
  and stored in `~/.claude-usage/session-history.json`. (`SparkChartView.swift` +
  `updatedHistory()` in `UsageLogic.swift`, unit-tested.)

### Fixed
- Widget could stop updating for several minutes after a session reset. When `/usage`
  briefly reports "0% used" with no reset time (right after a reset), `collect.sh` could
  leave `usage.json` empty, and a once-empty/corrupt file stayed stuck (the app couldn't
  parse it). `collect.sh` now never writes or keeps an empty/invalid file, and the app
  fast-polls while the reset time is temporarily missing.

## [1.3.4] - 2026-07-28

### Fixed
- Repeated "session reset" notifications (arriving ~every minute, even at 0% usage) and
  jumpy values shown right after a reset. Around a reset, `/usage` flips for a while between
  the just-expired window and the new one — each flip moved the reported reset time ~5h,
  which re-triggered the alert and bounced the displayed numbers. The app now ignores a
  reading that jumps >2h back to an already-expired window (keeps the later/new one), and
  the reset alert fires at most once per window (dedup on the reset epoch).

## [1.3.3] - 2026-07-27

### Changed
- Faster display update at a session reset. The spinning icon never re-read the cache, so
  the bar could keep spinning for up to a refresh cycle after the new window was already
  written. The spinner now re-reads the cache ~every 1.5s (leaving "resetting" promptly),
  and the reset poll interval dropped 8s → 5s.

## [1.3.2] - 2026-07-27

### Added
- GitHub Actions CI (`.github/workflows/tests.yml`): runs the unit tests on a
  GitHub-hosted macOS runner on every push/PR. Free for this public repo.

### Fixed
- Corrected stale file/function references in the README "Customizing" section after
  the source split (`AppDelegate.swift`, `level`/`timeLevel` in `UsageLogic.swift`).

## [1.3.1] - 2026-07-27

### Changed
- Split the single 640-line source into focused files: `UsageLogic.swift` (pure,
  UI-free logic), `HourglassIcon.swift` (icon drawing), `AppDelegate.swift` (controller),
  `main.swift` (entry). `build.sh` now compiles `standalone/*.swift`. No behavior change.

### Added
- Unit tests for the pure logic in `tests/` (parsing, remaining-time formatting, color
  thresholds, version compare, staleness), run with `./tests/run.sh` via plain `swiftc`.

## [1.3.0] - 2026-07-27

### Added
- "Check for Updates…" menu item: compares the app version against the latest GitHub
  release and, if newer, opens a Terminal that pulls the latest source and rebuilds (the
  app restarts itself). Uses `update.command`; the source repo path is embedded at build
  time so the app knows where to update from.

## [1.2.5] - 2026-07-27

### Changed
- Faster update right after a session reset. Instead of waiting for the next launchd
  collection (up to ~a minute), the app now polls every 8s during the last ~90s before
  and throughout a reset, so the new window appears within seconds. It self-stops once
  the new window loads (with a ~3 min safety cap).

## [1.2.4] - 2026-07-27

### Fixed
- Menu bar could stay stale for many minutes after the Mac woke from sleep. As a
  background (accessory) app it was subject to App Nap, which suspended the refresh
  timer — the collector kept the JSON fresh, but the app stopped re-reading it. The app
  now opts out of App Nap (idle system sleep still allowed) and refreshes immediately on
  `NSWorkspace.didWakeNotification` (with a short retry while the network comes back).

## [1.2.3] - 2026-07-22

### Fixed
- Reset notification still false-fired repeatedly: the reported session reset time drifts
  by a few minutes as the rolling window ages, and the previous >60s threshold caught that
  drift. A real reset only happens at expiry and jumps the reset time ~a full window (~5h)
  forward at once, so it now requires a >3h jump.

## [1.2.2] - 2026-07-22

### Fixed
- The "resetting" spinner no longer wobbles. It cycled block glyphs (◐◓◑◒) whose
  advance widths differed frame to frame, jittering the title. It now smoothly rotates
  the hourglass icon in a fixed-size square canvas, so the width stays constant.

## [1.2.1] - 2026-07-22

### Fixed
- Reset notification no longer false-fires. It keyed off any drop in session %, but a
  rolling 5-hour window's % dips on its own as old usage ages out. It now triggers only
  when the session reset time advances to a new window.

## [1.2.0] - 2026-07-22

### Added
- Selectable usage-alert threshold (Off / 70% / 80% / 90%) via a submenu.
- Reset notification: when a session resets, an alert notes capacity is back (requires alerts on).
- Compact mode (menu toggle): show only the session item to save menu bar width.
- Stale-data indicator: if the collector daemon stops updating, the menu bar dims and shows ⚠.
- About item (opens the project page; shows the app version).
- VoiceOver accessibility label carrying the full status.

### Changed
- Menu bar coloring is now per-item: session %, weekly %, and time-left are each
  colored by their own state, instead of a single color for the whole title.
  (session/weekly: 60%+ orange, 80%+ red; time: ≤60 min orange, ≤15 min red.)

### Fixed
- Colored menu bar text reverts to the default color while the menu is open, so it
  reads correctly on the blue highlight.

## [1.1.0] - 2026-07-22

### Added
- README preview figure (`docs/preview.svg`) showing the menu bar item and dropdown.
- `uninstall.sh`: guarded uninstaller (path guards, confirmation prompt, `--dry-run`
  and `-y` flags) that removes only what this project installs; never touches SwiftBar.
- Optional animations (menu toggle, persisted via UserDefaults): a drawn hourglass icon
  whose sand tracks session time left (stepped ~hourly), a spinner while a session is
  resetting, a full-turn hourglass flip when "Refresh now" is pressed, and a pulse when a
  percentage changes. Off falls back to a plain emoji.
- Tooltip with the full session/weekly breakdown on hover.
- "Copy status" menu item (copies the compact status to the clipboard).
- Opt-in usage alerts: a macOS notification when session or weekly crosses 80%
  (re-arms after dropping back below). Menu toggle, persisted.
- "Start at login" menu toggle, backed by enabling/disabling the launchd agent
  (does not kill the running app).
- Reset-imminent emphasis: the menu bar text turns red when the session resets
  within 15 minutes.
- Build now ad-hoc code-signs the app bundle (free) so notifications work reliably
  and Gatekeeper is satisfied.

### Fixed
- Session reset window no longer shows a nonsensical "364d23h" (and no red "Claude --"
  flash): during the brief reset window the widget now shows "↻ resetting". Root cause
  was over-eager year rollover in `collect.sh` — it now only rolls to next year for the
  Dec->Jan boundary (>40 days in the past), not for a reset that just elapsed. The app
  also reuses the last good values on a transient read failure.

## [1.0.0] - 2026-07-21

### Added
- Native macOS menu bar app (`ClaudeUsageBar`) built on `NSStatusItem`; no SwiftBar or
  other third-party app required.
- `collect.sh` daemon that parses `claude -p "/usage" --output-format json` into a
  normalized `~/.claude-usage/usage.json` cache. Collecting costs zero tokens/usage.
- Reset times stored as absolute epochs so the app computes time-left live, accurate to
  the minute.
- launchd agents: collector runs every minute; the app auto-starts at login.
- `install.sh` one-shot installer and `standalone/build.sh` app builder.
- Color thresholds in the menu bar (80%+ red, 60%+ orange).
- Optional SwiftBar plugin (`swiftbar/claude_usage.1m.sh`) for users who prefer SwiftBar.

[Unreleased]: https://github.com/ososos888/claude-usage-menubar/compare/v1.9.3...HEAD
[1.9.3]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.9.3
[1.9.2]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.9.2
[1.9.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.9.1
[1.9.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.9.0
[1.8.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.8.1
[1.8.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.8.0
[1.7.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.7.0
[1.6.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.6.1
[1.6.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.6.0
[1.5.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.5.0
[1.4.4]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.4.4
[1.4.3]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.4.3
[1.4.2]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.4.2
[1.4.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.4.1
[1.4.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.4.0
[1.3.4]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.3.4
[1.3.3]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.3.3
[1.3.2]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.3.2
[1.3.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.3.1
[1.3.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.3.0
[1.2.5]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.5
[1.2.4]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.4
[1.2.3]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.3
[1.2.2]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.2
[1.2.1]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.1
[1.2.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.2.0
[1.1.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.1.0
[1.0.0]: https://github.com/ososos888/claude-usage-menubar/releases/tag/v1.0.0
