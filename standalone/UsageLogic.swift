// Pure, UI-free logic for ClaudeUsageBar — kept separate so it can be unit-tested with
// plain swiftc (see ../tests/run.sh). No AppKit here.
import Foundation

// The two subscriptions this widget can track. Claude is the primary one; Codex is optional
// and simply absent when its CLI isn't installed or nobody is signed in.
enum Provider: String, Codable, CaseIterable {
    case claude, codex
    /// Full name, for the dropdown and notifications.
    var title: String { self == .claude ? "Claude" : "Codex" }
    /// One-letter menu bar tag, used only when both providers are shown side by side.
    var tag: String { self == .claude ? "C" : "X" }
}

// Parsed contents of ~/.claude-usage/usage.json (collect.sh, Claude) or
// ~/.claude-usage/codex-usage.json (collect-codex.sh, Codex). Both collectors write the same
// key names for the fields they share, so one struct covers both; the extras are per-provider
// and stay nil for the other (`modelLabel`/`modelPct` are Claude-only, `plan`/`resetCredits`
// and the window lengths are Codex-only).
struct Usage: Equatable {
    var sessionPct: Int?
    var sessionReset: String?
    var sessionEpoch: Double?
    var weeklyPct: Int?
    var weeklyReset: String?
    var weeklyEpoch: Double?
    var modelLabel: String?
    var modelPct: Int?
    var plan: String?              // Codex plan name, e.g. "plus"
    var resetCredits: Int?         // Codex rate-limit reset credits available
    var sessionWindowMins: Int?    // measured session window length (Codex reports it)
    var weeklyWindowMins: Int?
    var account: String?           // signed-in account fingerprint (Codex only), to spot a switch
    var error: String?
    var collectedAt: String?
    var checkedAt: String?

    /// Parse raw JSON bytes; nil only if the bytes aren't a JSON object.
    static func parse(_ data: Data) -> Usage? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return parse(obj)
    }
    static func parse(_ obj: [String: Any]) -> Usage {
        func int(_ k: String) -> Int? { (obj[k] as? Int) ?? (obj[k] as? Double).map { Int($0) } }
        func str(_ k: String) -> String? { obj[k] as? String }
        func dbl(_ k: String) -> Double? { (obj[k] as? Double) ?? (obj[k] as? Int).map { Double($0) } }
        var u = Usage()
        u.sessionPct = int("session_pct"); u.sessionReset = str("session_reset"); u.sessionEpoch = dbl("session_reset_epoch")
        u.weeklyPct = int("weekly_all_pct"); u.weeklyReset = str("weekly_all_reset"); u.weeklyEpoch = dbl("weekly_all_reset_epoch")
        u.modelLabel = str("weekly_model_label"); u.modelPct = int("weekly_model_pct")
        u.plan = str("plan"); u.resetCredits = int("reset_credits")
        u.sessionWindowMins = int("session_window_mins"); u.weeklyWindowMins = int("weekly_window_mins")
        u.account = str("account")
        u.error = str("error"); u.collectedAt = str("collected_at"); u.checkedAt = str("checked_at")
        return u
    }
}

// Severity used to color a menu bar item; mapped to a concrete NSColor in the view layer.
// `dim` is not a severity but a de-emphasis: provider tags, separators, and values we can no
// longer refresh.
enum UsageLevel { case normal, warn, critical, dim }

let usageImminentSeconds = 15 * 60

/// Color level for a percentage: 80%+ critical, 60%+ warn.
func level(forPct p: Int?) -> UsageLevel {
    guard let p = p else { return .normal }
    if p >= 80 { return .critical }
    if p >= 60 { return .warn }
    return .normal
}

/// Color level for time-left: red within 15 min of reset, orange within 60 min.
/// (The reset window itself, diff <= 30s, is handled elsewhere → normal.)
func timeLevel(epoch: Double?, now: Date = Date()) -> UsageLevel {
    guard let e = epoch else { return .normal }
    let diff = Int(e - now.timeIntervalSince1970)
    if diff <= 30 { return .normal }
    if diff <= usageImminentSeconds { return .critical }
    if diff <= 60 * 60 { return .warn }
    return .normal
}

struct Remain: Equatable { let text: String; let resetting: Bool }

/// Human-readable time until reset. `resetting` is true during the brief reset window
/// (just elapsed, about to elapse, or an implausibly large mid-reset value).
func remainingTime(epoch: Double?, maxSeconds: Int, short: Bool, now: Date = Date()) -> Remain? {
    guard let e = epoch else { return nil }
    let diff = Int(e - now.timeIntervalSince1970)
    if diff <= 30 || diff > maxSeconds {
        return Remain(text: short ? "resetting" : "resetting…", resetting: true)
    }
    let d = diff / 86400, h = (diff % 86400) / 3600, m = (diff % 3600) / 60
    let text: String
    if short {
        // Clock form (`4:53`) rather than `4h53m`: the menu bar pays for every character, and
        // two providers side by side made the old form wide enough to get the item clipped.
        // Days only ever show for a weekly window, which never reaches the bar.
        if d > 0 { text = "\(d)d\(h)h" } else { text = String(format: "%d:%02d", h, m) }
    } else {
        if d > 0 { text = "\(d)d \(h)h left" } else if h > 0 { text = "\(h)h \(m)m left" } else { text = "\(m)m left" }
    }
    return Remain(text: text, resetting: false)
}

/// Semantic version compare: -1 if a<b, 0 if equal, 1 if a>b.
func compareVersions(_ a: String, _ b: String) -> Int {
    let pa = a.split(separator: ".").map { Int($0) ?? 0 }
    let pb = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0 ..< max(pa.count, pb.count) {
        let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
        if x != y { return x < y ? -1 : 1 }
    }
    return 0
}

/// Whether to adopt a freshly-read reading or ignore it as an oscillation back to an
/// already-expired window. Around a reset, `/usage` flips between the just-reset old window
/// and the new one; once we've locked onto the later (new) window, a reading whose session
/// reset time jumps more than `thresholdSeconds` *earlier* is a stale old-window flip.
/// (Normal drift is only minutes, so it's always adopted.)
/// A reading from a different signed-in account is always adopted: its window is unrelated to
/// the old account's and may legitimately reset hours earlier.
func shouldAdopt(newEpoch: Double?, lastEpoch: Double?, newAccount: String? = nil, lastAccount: String? = nil,
                 thresholdSeconds: Double = 2 * 3600) -> Bool {
    if isAccountSwitch(newAccount: newAccount, lastAccount: lastAccount) { return true }
    guard let ne = newEpoch, let oe = lastEpoch else { return true }
    return !(oe - ne > thresholdSeconds)
}

/// Both readings name an account and they differ. A missing fingerprint (older collector,
/// Claude) is never treated as a switch.
func isAccountSwitch(newAccount: String?, lastAccount: String?) -> Bool {
    guard let n = newAccount, let o = lastAccount else { return false }
    return n != o
}

// A recorded session-usage sample and the rolling history for the current session window.
struct HistoryPoint: Equatable, Codable { let t: Double; let pct: Int }
struct SessionHistory: Equatable, Codable {
    var windowEpoch: Double?    // the session reset epoch this history belongs to
    var points: [HistoryPoint]
}

/// Append a sample to the session history, resetting it when a new session window begins.
///   - a new window (reset time jumps > 1h forward) clears the points, and so does a window
///     whose reset time has passed (a stale reading, or one with no reset time yet)
///   - once a window's reset time stops sliding, samples from before its start are dropped
///   - samples are throttled to ~one per `minInterval` seconds, but never faster than the
///     window needs: a 7-day window sampled every 50 s would fill `historyTargetSamples` in
///     eight hours and the chart would show only the tail of the window
///   - the history is capped at `maxPoints`
///   - `newWindowJump` is how far the reset time must move forward to count as a new window.
///     An hour suits a 5-hour session; a weekly limit uses a day, so a rolling reset that
///     slid forward while the app was closed for a few hours does not wipe the week.
func updatedHistory(_ h: SessionHistory, sessionEpoch: Double?, pct: Int?, now: Double,
                    windowSeconds: Double = 5 * 3600, minInterval: Double = 50, maxPoints: Int = 600,
                    newWindowJump: Double = 3600) -> SessionHistory {
    var out = h
    if let se = sessionEpoch, se <= now - windowEndGraceSeconds {
        // A reset time already in the past names a window that is over: a reading still
        // carrying it is a stale one from that window. Close the window and record nothing,
        // so its peak does not open the next window's line.
        if out.windowEpoch != nil || !out.points.isEmpty { out = SessionHistory(windowEpoch: nil, points: []) }
        return out
    }
    if let se = sessionEpoch {
        let isNew = (out.windowEpoch == nil) || (se - out.windowEpoch! > newWindowJump)  // new window (reset)
        out.windowEpoch = se
        if isNew { out.points = [] }   // wipe on reset; record only what we actually measure
        // An idle window has no fixed reset yet: it slides with the clock, a full window away
        // (Codex reports one before first use). Once it holds still the window has started,
        // and readings from before its start belong to the idle stretch, not to this window.
        if se - now < windowSeconds - rollingWindowToleranceSeconds {
            let start = se - windowSeconds - rollingWindowToleranceSeconds
            out.points.removeAll { $0.t < start }
        }
    } else if let we = out.windowEpoch, now > we + windowEndGraceSeconds {
        // The recorded window has ended and no new reset time is reported yet (right after a
        // reset /usage says "0% used" with no reset time). Start over, or the running peak
        // of the old window would be held into the new one.
        out = SessionHistory(windowEpoch: nil, points: [])
    }
    guard let p = pct else { return out }
    let interval = max(minInterval, windowSeconds / Double(historyTargetSamples))
    if let last = out.points.last, now - last.t < interval { return out }
    // Cumulative-since-reset view: over a short window usage effectively only climbs, so a dip
    // is read as roll-off noise and held at the running peak. Over a long one (a weekly limit)
    // usage genuinely ages out of the window and falling back is the true reading — holding the
    // peak there would freeze the line at a high-water mark for days.
    let pct = windowSeconds <= monotonicWindowSeconds ? max(p, out.points.last?.pct ?? p) : p
    out.points.append(HistoryPoint(t: now, pct: pct))
    // Drop anything older than the current window — leftover garbage if a reset was ever
    // missed (app not running at reset, etc.). Keyed on `now`, not the drifting reset time.
    let cutoff = now - windowSeconds - 600
    out.points.removeAll { $0.t < cutoff }
    if out.points.count > maxPoints { out.points.removeFirst(out.points.count - maxPoints) }
    return out
}

/// How long past its reset time a window still counts as current. Claude's reset times are
/// parsed from minute-resolution text, so they can be up to a minute early.
let windowEndGraceSeconds: Double = 60

/// Longest window over which a usage dip is treated as noise rather than as real roll-off.
/// Claude's 5-hour session sits well inside it; a weekly limit does not.
let monotonicWindowSeconds: Double = 12 * 3600

/// Samples to spread across a window. The interval is derived from it so a long window is
/// covered end to end; `maxPoints` stays a separate safety cap on what is kept.
let historyTargetSamples = 600

private let staleISOFormatter = ISO8601DateFormatter()

/// True if an ISO-8601 timestamp is older than `seconds`. Unparsable/missing → false.
func isOlderThan(_ iso: String?, seconds: Double, now: Date = Date()) -> Bool {
    guard let s = iso, let d = staleISOFormatter.date(from: s) else { return false }
    return now.timeIntervalSince1970 - d.timeIntervalSince1970 > seconds
}

/// True if the collector's `checked_at` timestamp is older than `staleSeconds`, i.e. the
/// daemon isn't even running. Note a *failing* collector still refreshes `checked_at` —
/// use `isDataUntrusted` to ask whether the values themselves are still believable.
func isStale(checkedAt: String?, now: Date = Date(), staleSeconds: Double = 180) -> Bool {
    isOlderThan(checkedAt, seconds: staleSeconds, now: now)
}

/// `error` values collect.sh writes when the CLI has no usable credentials. Both are fixed
/// by signing in again, so the app treats them the same way.
let loggedOutErrors: Set<String> = ["logged_out", "auth_expired"]

/// Claude Code is signed out (or its token expired): usage can't be read at all.
func isLoggedOut(_ u: Usage) -> Bool {
    guard let e = u.error else { return false }
    return loggedOutErrors.contains(e)
}

/// Whether the cached values must no longer be presented as live. Keyed on `collected_at`
/// (last *successful* collection) rather than `checked_at`, because a failing run keeps
/// bumping `checked_at` — which is why a signed-out Mac used to keep showing stale numbers
/// as if nothing were wrong.
func isDataUntrusted(_ u: Usage, now: Date = Date(), staleSeconds: Double = 180) -> Bool {
    if u.error != nil { return true }
    return isOlderThan(u.collectedAt, seconds: staleSeconds, now: now)
}

/// Whether to show the brief reset animation. A reset is only believable while collection
/// is actually succeeding: a frozen reset epoch from a failing collector (signed out, say)
/// elapses on its own and would otherwise spin the hourglass forever.
func showResetting(_ u: Usage, maxSeconds: Int, now: Date = Date()) -> Bool {
    guard !isDataUntrusted(u, now: now) else { return false }
    return remainingTime(epoch: u.sessionEpoch, maxSeconds: maxSeconds, short: true, now: now)?.resetting ?? false
}

/// One-shot gate for the signed-out notification: fires on the transition into the
/// signed-out state and re-arms only once usage is readable again. Reset notifications have
/// misfired repeatedly in this app's history, so this guard is explicit and unit-tested.
func shouldNotifyLogout(loggedOut: Bool, alreadyNotified: inout Bool) -> Bool {
    guard loggedOut else { alreadyNotified = false; return false }
    if alreadyNotified { return false }
    alreadyNotified = true
    return true
}

// MARK: - Provider availability and window lengths

/// Codex reported no usage we can show. Codex is optional, so these states hide the Codex
/// half of the widget entirely instead of nagging about a product the user may not use.
let codexAbsentErrors: Set<String> = ["not_installed", "logged_out"]

/// Whether a Codex reading is worth putting on screen: the collector found the CLI, somebody
/// is signed in, and at least one percentage has been read at some point.
func isCodexAvailable(_ u: Usage?) -> Bool {
    guard let u = u else { return false }
    if let e = u.error, codexAbsentErrors.contains(e) { return false }
    return u.sessionPct != nil || u.weeklyPct != nil
}

/// Length of the session window in seconds. Claude's is a fixed 5 hours; Codex reports its
/// own (`windowDurationMins`, 300 today) so a future change doesn't silently skew the chart.
func sessionWindowSeconds(_ u: Usage?, fallback: Double = 5 * 3600) -> Double {
    guard let m = u?.sessionWindowMins, m > 0 else { return fallback }
    return Double(m) * 60
}

/// What to call a usage window of this length. Plans differ in what they meter: Claude's is a
/// rolling 5 hours, and a Codex plan may meter a 5-hour window, a weekly one, or only one of
/// the two — so the name has to follow the measured window rather than be assumed.
func windowLabel(minutes: Int?) -> String {
    guard let m = minutes, m > 0 else { return "Session" }   // Claude reports no length; it is 5h
    if m <= 12 * 60 { return "Session" }
    if m >= 6 * 24 * 60 { return "Weekly" }
    if m % (24 * 60) == 0 { return "\(m / (24 * 60))d window" }
    return "\(m / 60)h window"
}

/// Name for a provider's second window. It is the longer of the two by construction, so an
/// unreported length means weekly rather than falling back to the session name.
func secondWindowLabel(_ u: Usage) -> String { windowLabel(minutes: u.weeklyWindowMins ?? 7 * 24 * 60) }

/// Largest remaining time still believable for a weekly window: 7 days plus a day of slack.
/// Anything above it is a mid-reset parse artifact, not a real reading.
let weeklyMaxSeconds = 8 * 86400

/// Largest remaining time still believable for a session window: the window plus an hour of
/// slack. Anything above it is a mid-reset parse artifact, not a real reading.
func sessionMaxSeconds(_ u: Usage?, fallback: Int = 6 * 3600) -> Int {
    guard let m = u?.sessionWindowMins, m > 0 else { return fallback }
    return m * 60 + 3600
}

// MARK: - Display options (persisted in UserDefaults by the app)

/// Which providers the menu bar itself shows. The dropdown always lists everything available.
enum BarMode: String, CaseIterable {
    case both, claudeOnly, codexOnly
    var title: String {
        switch self {
        case .both: return "Claude + Codex"
        case .claudeOnly: return "Claude only"
        case .codexOnly: return "Codex only"
        }
    }
}

/// How the session trend chart(s) are drawn in the dropdown.
enum ChartMode: String, CaseIterable {
    case stacked, overlay, claudeOnly, codexOnly, off
    var title: String {
        switch self {
        case .stacked: return "Two charts (stacked)"
        case .overlay: return "One chart (overlaid)"
        case .claudeOnly: return "Claude only"
        case .codexOnly: return "Codex only"
        case .off: return "Off"
        }
    }
}

/// Providers to chart, in draw order, given the mode and what data exists.
func chartProviders(_ mode: ChartMode, codexAvailable: Bool) -> [Provider] {
    switch mode {
    case .off: return []
    case .claudeOnly: return [.claude]
    case .codexOnly: return codexAvailable ? [.codex] : [.claude]
    case .stacked, .overlay: return codexAvailable ? [.claude, .codex] : [.claude]
    }
}

// MARK: - Menu bar rendering

/// A drawn hourglass standing in for a run of text: sand level = `remaining` of `windowHours`.
struct HourglassSpec: Equatable { let remaining: Int; let windowHours: Int }

/// One colored run of menu bar text. When `hourglass` is set the view draws that icon instead
/// of the text, and `text` is the plain-text stand-in used for "Copy status" and VoiceOver.
/// When `brand` is set the run is painted in that provider's colour instead of `level`'s —
/// used for the `C` / `X` tags, so each provider's figures are identifiable at a glance.
struct Seg: Equatable {
    let text: String
    let level: UsageLevel
    var hourglass: HourglassSpec?
    var brand: Provider?
    init(text: String, level: UsageLevel, hourglass: HourglassSpec? = nil, brand: Provider? = nil) {
        self.text = text; self.level = level; self.hourglass = hourglass; self.brand = brand
    }
}

/// What the status item's image should be. The item has exactly one image slot, so the drawn
/// hourglass can only stand for one session window — it is therefore used only when a single
/// provider is on the bar, and both providers fall back to a plain ⏳ glyph.
/// `hourglass(remainingSeconds, windowHours)` — the sand level needs both the time left and
/// the length of the window it is measured against.
enum BarIcon: Equatable { case none, hourglass(Int, Int), spinner }

/// A weekly-usage progress bar drawn behind a run of menu bar segments: the run `range` of
/// `segments` belonging to `provider`, filled to `fraction` (0...1) of the weekly window.
/// `elapsed` (0...1) is how far through the weekly window now is, drawn as a small ▼ on the
/// bar; nil on a rolling limit, which has no reset boundary to count towards.
struct WeeklyBand: Equatable {
    let provider: Provider; let fraction: Double; let range: Range<Int>
    var elapsed: Double? = nil
}

struct BarRender: Equatable { let segments: [Seg]; let icon: BarIcon; var bands: [WeeklyBand] = [] }

/// The weekly fraction to draw behind a provider's figures, or nil when there is nothing
/// trustworthy to show: no reading, signed out, stale data, or a plan without a weekly window.
func weeklyBandFraction(_ u: Usage?, now: Date) -> Double? {
    guard let u = u, !isLoggedOut(u), !isDataUntrusted(u, now: now), let w = u.weeklyPct else { return nil }
    return min(1, max(0, Double(w) / 100))
}

/// How far through the weekly window `now` is (0...1), or nil without a real reset boundary.
func weeklyElapsedFraction(_ u: Usage?, now: Date) -> Double? {
    guard let u = u else { return nil }
    let window = (u.weeklyWindowMins ?? 0) > 0 ? Double(u.weeklyWindowMins!) * 60 : 7 * 86400
    let d = chartDomain(resetEpoch: u.weeklyEpoch, windowSeconds: window, now: now.timeIntervalSince1970)
    guard !d.anchoredToNow else { return nil }
    return min(1, max(0, (now.timeIntervalSince1970 - d.start) / window))
}

/// A single-provider bar with that provider's weekly band behind all of its text.
private func banded(_ r: BarRender, _ p: Provider, _ u: Usage?, now: Date) -> BarRender {
    guard let f = weeklyBandFraction(u, now: now), !r.segments.isEmpty else { return r }
    return BarRender(segments: r.segments, icon: r.icon,
                     bands: [WeeklyBand(provider: p, fraction: f, range: 0..<r.segments.count,
                                        elapsed: weeklyElapsedFraction(u, now: now))])
}

/// Menu bar text for a single provider — the historical format: `s14% · w25% · ⏳3h58m`.
private func singleBar(_ u: Usage?, compact: Bool, animations: Bool, now: Date) -> BarRender {
    guard let u = u else { return BarRender(segments: [Seg(text: "Claude --", level: .critical)], icon: .none) }
    // Signed out: the numbers are unknowable until the user signs in, so make the bar itself
    // the call to action instead of showing figures we can no longer refresh.
    if isLoggedOut(u) { return BarRender(segments: [Seg(text: "⚠ Sign in", level: .critical)], icon: .none) }
    let s = u.sessionPct.map(String.init) ?? "?"
    // `s` / `w` name the window, not the position: a plan that meters only a weekly window
    // has no session to report, and labelling it `s` would be a lie.
    let tag = windowLabel(minutes: u.sessionWindowMins).hasPrefix("Weekly") ? "w" : "s"
    let second = u.weeklyPct.map(String.init)   // nil when the plan meters one window only
    // Otherwise untrusted (collector stopped or failing): dim and mark, don't imply the old
    // numbers are live.
    if isDataUntrusted(u, now: now) {
        var body = "⚠ \(tag)\(s)%"
        if !compact, let w = second { body += " · w\(w)%" }
        return BarRender(segments: [Seg(text: body, level: .dim)], icon: .none)
    }
    let maxSecs = sessionMaxSeconds(u)
    var segs: [Seg] = [Seg(text: "\(tag)\(s)%", level: level(forPct: u.sessionPct))]
    if !compact, let w = second {
        segs.append(Seg(text: " · ", level: .normal))
        segs.append(Seg(text: "w\(w)%", level: level(forPct: u.weeklyPct)))
    }
    guard let r = remainingTime(epoch: u.sessionEpoch, maxSeconds: maxSecs, short: true, now: now) else {
        return BarRender(segments: segs, icon: .none)
    }
    if r.resetting {
        segs.append(Seg(text: animations ? " · resetting" : " · ↻ resetting", level: .normal))
        return BarRender(segments: segs, icon: animations ? .spinner : .none)
    }
    let timeLvl = timeLevel(epoch: u.sessionEpoch, now: now)
    if animations, let epoch = u.sessionEpoch {
        segs.append(Seg(text: " · ", level: .normal))
        segs.append(Seg(text: r.text, level: timeLvl))
        let windowHours = max(1, Int((sessionWindowSeconds(u) / 3600).rounded()))
        return BarRender(segments: segs, icon: .hourglass(Int(epoch - now.timeIntervalSince1970), windowHours))
    }
    segs.append(Seg(text: " · ⏳", level: .normal))
    segs.append(Seg(text: r.text, level: timeLvl))
    return BarRender(segments: segs, icon: .none)
}

/// One provider's share of a two-provider menu bar: `C 14% ⏳3h58m`. Weekly is dropped here —
/// four percentages plus two clocks is more width than a menu bar should take, so weekly
/// lives in the dropdown and the tooltip.
private func dualPart(_ p: Provider, _ u: Usage?, compact: Bool, animations: Bool, now: Date) -> [Seg] {
    let tag = Seg(text: "\(p.tag) ", level: .dim, brand: p)
    guard let u = u else { return [tag, Seg(text: "--", level: .critical)] }
    if isLoggedOut(u) { return [tag, Seg(text: "⚠", level: .critical)] }
    let pct = u.sessionPct.map { "\($0)%" } ?? "?%"
    if isDataUntrusted(u, now: now) { return [tag, Seg(text: "⚠\(pct)", level: .dim)] }
    var segs = [tag, Seg(text: pct, level: level(forPct: u.sessionPct))]
    guard !compact else { return segs }
    guard let r = remainingTime(epoch: u.sessionEpoch, maxSeconds: sessionMaxSeconds(u), short: true, now: now)
    else { return segs }
    if r.resetting {
        segs.append(Seg(text: " ↻", level: .normal))
    } else {
        // With animations on this run is drawn as the same minimal hourglass the
        // single-provider bar puts in the image slot, inline this time so both providers can
        // have one. Off, it stays the plain ⏳ glyph.
        let hg = animations ? u.sessionEpoch.map {
            HourglassSpec(remaining: Int($0 - now.timeIntervalSince1970),
                          windowHours: max(1, Int((sessionWindowSeconds(u) / 3600).rounded())))
        } : nil
        segs.append(Seg(text: " ⏳", level: .normal, hourglass: hg))
        segs.append(Seg(text: r.text, level: timeLevel(epoch: u.sessionEpoch, now: now)))
    }
    return segs
}

/// The complete menu bar for the current readings and options.
///   - one provider  → the historical format, drawn hourglass and reset spinner included
///   - two providers → `C 14% ⏳3h58m · X 83% ⏳2h47m`, text glyphs only (one image slot)
/// A `codexOnly` bar falls back to Claude when Codex has nothing to show, so the bar is
/// never blank just because the second CLI isn't signed in.
func menuBarRender(claude: Usage?, codex: Usage?, mode: BarMode, compact: Bool,
                   animations: Bool, now: Date = Date()) -> BarRender {
    let codexOK = isCodexAvailable(codex)
    let claudeBar = { banded(singleBar(claude, compact: compact, animations: animations, now: now),
                             .claude, claude, now: now) }
    switch mode {
    case .claudeOnly:
        return claudeBar()
    case .codexOnly:
        guard codexOK else { return claudeBar() }
        return banded(singleBar(codex, compact: compact, animations: animations, now: now), .codex, codex, now: now)
    case .both:
        guard codexOK else { return claudeBar() }
        var segs: [Seg] = []
        var bands: [WeeklyBand] = []
        for (p, u) in [(Provider.claude, claude), (.codex, codex)] {
            if !segs.isEmpty { segs.append(Seg(text: " · ", level: .dim)) }
            let part = dualPart(p, u, compact: compact, animations: animations, now: now)
            if let f = weeklyBandFraction(u, now: now) {
                bands.append(WeeklyBand(provider: p, fraction: f, range: segs.count..<(segs.count + part.count),
                                        elapsed: weeklyElapsedFraction(u, now: now)))
            }
            segs.append(contentsOf: part)
        }
        return BarRender(segments: segs, icon: .none, bands: bands)
    }
}

/// Plain-text version of a rendered bar — used for "Copy status".
func barText(_ r: BarRender) -> String { r.segments.map { $0.text }.joined() }

// MARK: - Dropdown / tooltip text

/// The detail lines for one provider, as they appear in the dropdown and the tooltip.
/// Nil-safe and source-agnostic: it reads whichever fields the provider's collector filled in.
func detailLines(_ p: Provider, _ u: Usage, now: Date = Date()) -> [String] {
    // No provider name here: the caller adds one when there are two providers to tell apart.
    if isLoggedOut(u) { return ["Signed out — usage tracking is paused"] }
    var lines: [String] = []
    let s = u.sessionPct.map(String.init) ?? "?"
    let sRem = remainingTime(epoch: u.sessionEpoch, maxSeconds: sessionMaxSeconds(u), short: false, now: now)?.text
        ?? u.sessionReset.map { "resets \($0)" } ?? "reset time unknown"
    lines.append("\(windowLabel(minutes: u.sessionWindowMins)): \(s)% used · \(sRem)")
    // A plan may meter only one window; there is nothing to report for a second one.
    if let wp = u.weeklyPct {
        let wRem = remainingTime(epoch: u.weeklyEpoch, maxSeconds: weeklyMaxSeconds, short: false, now: now)?.text
            ?? u.weeklyReset.map { "resets \($0)" } ?? "reset time unknown"
        lines.append(p == .claude ? "Weekly (all models): \(wp)% used · \(wRem)"
                                  : "\(secondWindowLabel(u)): \(wp)% used · \(wRem)")
    }
    if let ml = u.modelLabel, let mp = u.modelPct { lines.append("Weekly (\(ml)): \(mp)%") }
    if let plan = u.plan {
        var line = "Plan: \(plan)"
        if let c = u.resetCredits, c > 0 { line += " · \(c) rate-limit reset\(c == 1 ? "" : "s") available" }
        lines.append(line)
    }
    return lines
}

/// Hover text for the status item: every available provider, then freshness.
func tooltipText(claude: Usage?, codex: Usage?, now: Date = Date()) -> String {
    var lines: [String] = []
    let showCodex = isCodexAvailable(codex)
    func block(_ p: Provider, _ u: Usage) {
        // Prefix each line with the provider only when there are two blocks to tell apart.
        let body = detailLines(p, u, now: now)
        lines.append(contentsOf: showCodex ? body.map { "\(p.title) · \($0)" } : body)
        if let ca = u.collectedAt, !showCodex { lines.append("Updated: \(ca)") }
        if isStale(checkedAt: u.checkedAt, now: now) {
            lines.append("⚠ \(p.title): data may be stale — the collector daemon may have stopped.")
        } else if isDataUntrusted(u, now: now), !isLoggedOut(u) {
            lines.append("⚠ \(p.title): not updating — the last collection failed\(u.error.map { " (\($0))" } ?? "").")
        }
    }
    if let c = claude {
        if isLoggedOut(c), !showCodex {
            return "Claude Code is signed out — usage tracking is paused.\n"
                 + "Click the menu bar item and choose \"Sign in to Claude…\"."
        }
        block(.claude, c)
    } else {
        lines.append("Claude: no data (daemon not running?)")
    }
    if showCodex, let x = codex { block(.codex, x) }
    return lines.joined(separator: "\n")
}

// MARK: - Structured detail rows (the side-by-side dropdown panels)

/// One line of a provider's panel, split so the columns can be aligned across providers:
/// `Session   14%   3h 58m left`. `trailing` is empty when there is no reset time to show.
struct DetailRow: Equatable { let label: String; let value: String; let trailing: String }

/// A provider's readings as aligned rows. Same facts as `detailLines`, which stays the
/// single-string form used for the tooltip; this is the form the dropdown lays out in columns.
func detailRows(_ p: Provider, _ u: Usage, now: Date = Date()) -> [DetailRow] {
    let firstLabel = windowLabel(minutes: u.sessionWindowMins)
    if isLoggedOut(u) {
        return [DetailRow(label: firstLabel, value: u.sessionPct.map { "\($0)%" } ?? "?", trailing: "last measured"),
                DetailRow(label: "Weekly", value: u.weeklyPct.map { "\($0)%" } ?? "?", trailing: "")]
    }
    var rows: [DetailRow] = []
    let sRem = remainingTime(epoch: u.sessionEpoch, maxSeconds: sessionMaxSeconds(u), short: false, now: now)?.text
        ?? u.sessionReset.map { "resets \($0)" } ?? ""
    rows.append(DetailRow(label: firstLabel, value: u.sessionPct.map { "\($0)%" } ?? "?", trailing: sRem))
    // A plan may meter only one window; an absent second one gets no row rather than a "?".
    if let wp = u.weeklyPct {
        let wRem = remainingTime(epoch: u.weeklyEpoch, maxSeconds: weeklyMaxSeconds, short: false, now: now)?.text
            ?? u.weeklyReset.map { "resets \($0)" } ?? ""
        rows.append(DetailRow(label: p == .claude ? "Weekly" : secondWindowLabel(u),
                              value: "\(wp)%", trailing: wRem))
    }
    if let ml = u.modelLabel, let mp = u.modelPct {
        rows.append(DetailRow(label: ml, value: "\(mp)%", trailing: ""))
    }
    if let plan = u.plan {
        let credits = (u.resetCredits ?? 0) > 0 ? "\(u.resetCredits!) reset\(u.resetCredits! == 1 ? "" : "s") available" : ""
        rows.append(DetailRow(label: "Plan", value: plan, trailing: credits))
    }
    return rows
}

private let updatedISOParser = ISO8601DateFormatter()
private let updatedClockFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"      // local time; the collector writes UTC
    return f
}()

/// The collection time as a local wall clock (`17:26`). The panels have no room for a full
/// ISO timestamp, and "when was this last true" is the only question it answers.
func updatedClock(_ iso: String?) -> String? {
    guard let s = iso, let d = updatedISOParser.date(from: s) else { return nil }
    return updatedClockFormatter.string(from: d)
}


// MARK: - Chart x-axis

/// The unit an x-axis tick is counted in.
enum AxisUnit: Equatable { case hours, days }

/// Tick spacing for a window of `spanSeconds`, kept to a readable handful of gridlines
/// whether the window is five hours or a week.
struct AxisTicks: Equatable { let step: Double; let unit: AxisUnit; let count: Int }

func axisTicks(spanSeconds: Double) -> AxisTicks {
    let span = max(spanSeconds, 1)
    let step: Double
    let unit: AxisUnit
    switch span {
    case ..<(8 * 3600 + 1):     step = 3600;      unit = .hours   // 5h window → 0h…5h
    case ..<(2 * 86400 + 1):    step = 6 * 3600;  unit = .hours   // a day or two → every 6h
    case ..<(4 * 86400 + 1):    step = 12 * 3600; unit = .hours
    default:                    step = 86400;     unit = .days    // a week → 0d…7d
    }
    return AxisTicks(step: step, unit: unit, count: max(1, Int((span / step).rounded())))
}

/// Label for the `index`-th tick: `3h`, `18h`, `5d`.
func axisTickLabel(_ index: Int, _ ticks: AxisTicks) -> String {
    let seconds = Double(index) * ticks.step
    switch ticks.unit {
    case .hours: return "\(Int((seconds / 3600).rounded()))h"
    case .days:  return "\(Int((seconds / 86400).rounded()))d"
    }
}


// MARK: - Chart x-domain

/// Where a chart's x-axis starts and ends, and whether it is anchored to now.
///
/// Normally a window has a real boundary: it runs from `reset − length` to `reset`, and that
/// is what makes "0h…5h since the reset" comparable between windows.
///
/// A rolling limit has no such boundary. Codex's weekly limit reports `resetsAt` as the moment
/// the oldest counted usage ages out, so with little or no usage it answers "now + 7 days" and
/// slides forward every single collection. Anchoring to that would put the window start at
/// *now*, leaving every sample already recorded behind the left edge — the whole line piles up
/// on the y-axis. When the reset is a full window away there is nothing to anchor to, so the
/// domain is pinned to now and the axis reads as time ago.
struct ChartDomain: Equatable { let start: Double; let end: Double; let anchoredToNow: Bool }

/// Tolerance on "a full window away". The collectors run once a minute, so a sliding reset
/// stays within about a minute of the full length; a real boundary older than this reads as
/// the boundary it is.
let rollingWindowToleranceSeconds: Double = 600

func chartDomain(resetEpoch: Double?, windowSeconds: Double, now: Double) -> ChartDomain {
    guard let reset = resetEpoch, reset > 0 else {
        return ChartDomain(start: now - windowSeconds, end: now, anchoredToNow: true)
    }
    if reset - now >= windowSeconds - rollingWindowToleranceSeconds {
        return ChartDomain(start: now - windowSeconds, end: now, anchoredToNow: true)
    }
    return ChartDomain(start: reset - windowSeconds, end: reset, anchoredToNow: false)
}

/// Label for the `index`-th tick when the domain is anchored to now: the left edge is a whole
/// window ago and the right edge is the present, so the ticks count down to `now`.
func axisTickLabelAgo(_ index: Int, _ ticks: AxisTicks, span: Double) -> String {
    let remaining = span - Double(index) * ticks.step
    if remaining <= ticks.step / 2 { return "now" }
    switch ticks.unit {
    case .hours: return "\(Int((remaining / 3600).rounded()))h"
    case .days:  return "\(Int((remaining / 86400).rounded()))d"
    }
}


// MARK: - Panel style and the segmented pace bar

/// How each provider's usage is drawn in the dropdown panel.
enum PanelStyle: String, CaseIterable {
    case chart, bars, both
    var title: String {
        switch self {
        case .chart: return "Trend chart"
        case .bars: return "Pace bars"
        case .both: return "Chart + pace bars"
        }
    }
}

/// One usage window drawn as a progress bar whose fill is split by time.
///
/// Each segment is the usage added during one time bucket (an hour of a 5-hour session, a day
/// of a week), so a wide segment is a steep stretch of the trend line. `baseline` is usage
/// already present when recording began, which cannot be attributed to any bucket.
struct PaceBar: Equatable {
    let label: String
    let pct: Int
    let baseline: Double          // percentage points recorded before history began
    let segments: [Double]        // percentage points per bucket, oldest first
    let currentIndex: Int?        // bucket containing now
    let bucketLabels: [String]    // ruler labels, one per bucket end (1h…5h, 1d…7d)
    let elapsed: Double?          // 0…1 of the window elapsed; nil on a rolling limit
    let paceRatio: Double?        // pct ÷ (elapsed × 100); nil when not meaningful
    let projection: String?       // "at this pace: out ~13:40" / "~72% by reset"
    let trailing: String          // remaining time text
}

/// Bucket length for a window: hourly up to half a day, daily beyond.
func paceBucketSeconds(windowSeconds: Double) -> Double {
    windowSeconds <= monotonicWindowSeconds ? 3600 : 86400
}

/// Usage per time bucket since the window start.
///   - the value at a bucket's end is the last sample at or before it
///   - the bucket holding `now` ends at the live reading, so the bar always sums to `pct`
///   - a dip (usage ageing out of a rolling limit) never makes a segment negative; when that
///     leaves the parts summing past `pct`, they are scaled down to fit
func paceSegments(points: [HistoryPoint], windowStart: Double, windowSeconds: Double,
                  bucketSeconds: Double, pct: Int, now: Double)
    -> (baseline: Double, segments: [Double], currentIndex: Int?) {
    let count = max(1, Int((windowSeconds / bucketSeconds).rounded(.up)))
    let pts = points.sorted { $0.t < $1.t }
    let current = Double(max(0, pct))
    guard let first = pts.first else {
        // Nothing recorded: the whole reading is unattributed.
        return (current, Array(repeating: 0, count: count), nil)
    }
    // Samples from before this window belong to an earlier one only on a fixed window; there
    // the baseline is whatever the first in-window sample says.
    let baseline = Double(first.pct)
    let nowIdx = Int(((now - windowStart) / bucketSeconds).rounded(.down))
    var segs = Array(repeating: 0.0, count: count)
    var prev = baseline
    for i in 0 ..< count {
        let end = windowStart + Double(i + 1) * bucketSeconds
        if end <= first.t { continue }               // before recording began
        if i > nowIdx { break }                      // the future
        var v: Double
        if i == nowIdx {
            v = current
        } else {
            v = Double(pts.last { $0.t <= end }?.pct ?? first.pct)
        }
        if v < 0 { v = 0 }
        segs[i] = max(0, v - prev)
        prev = v
    }
    let sum = baseline + segs.reduce(0, +)
    if sum > current, sum > 0 {
        let k = current / sum
        return (baseline * k, segs.map { $0 * k }, (0 ..< count).contains(nowIdx) ? nowIdx : nil)
    }
    return (baseline, segs, (0 ..< count).contains(nowIdx) ? nowIdx : nil)
}

private let paceClock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
private let paceDayClock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE HH:mm"; return f }()

/// Build the pace bar for one window.
///   - the even-pace marker and ratio need a real boundary; a rolling limit (`anchoredToNow`)
///     has no reset to pace towards, so both are left out there
///   - the ratio is held back for the first 5% of a window, where one early burst would read
///     as a wildly fast pace
func paceBar(label: String, pct: Int?, points: [HistoryPoint], domain: ChartDomain,
             trailing: String, now: Double) -> PaceBar? {
    guard let pct = pct else { return nil }
    let window = max(domain.end - domain.start, 1)
    let bucket = paceBucketSeconds(windowSeconds: window)
    let parts = paceSegments(points: points, windowStart: domain.start, windowSeconds: window,
                             bucketSeconds: bucket, pct: pct, now: now)
    // Ruler labels for the end of each bucket: 1h…5h, 1d…7d.
    let labels: [String] = parts.segments.indices.map { i in bucket < 86400 ? "\(i + 1)h" : "\(i + 1)d" }
    var elapsed: Double?, ratio: Double?, projection: String?
    if !domain.anchoredToNow {
        let e = min(max((now - domain.start) / window, 0), 1)
        elapsed = e
        if e >= 0.05, pct > 0 {
            let r = Double(pct) / (e * 100)
            ratio = r
            let runOut = domain.start + (now - domain.start) * 100 / Double(pct)
            if pct >= 100 {
                projection = nil
            } else if runOut < domain.end {
                let f = bucket < 86400 ? paceClock : paceDayClock
                projection = "at this pace: out ~\(f.string(from: Date(timeIntervalSince1970: runOut)))"
            } else {
                projection = "at this pace: ~\(Int((r * 100).rounded()))% by reset"
            }
        }
    }
    return PaceBar(label: label, pct: pct, baseline: parts.baseline, segments: parts.segments,
                   currentIndex: parts.currentIndex, bucketLabels: labels, elapsed: elapsed,
                   paceRatio: ratio, projection: projection, trailing: trailing)
}

/// How far back the usage slope looks.
let usagePaceLookback: Double = 10 * 60

/// Usage growth over the samples (oldest to newest), relative to the window: 1.0 means usage
/// is rising at the rate that would use the whole window up over its full length (20%/h on a
/// 5-hour session). Nil until the samples span at least a minute.
func usagePace(_ pts: [HistoryPoint], windowSeconds: Double) -> Double? {
    guard let a = pts.first, let b = pts.last, b.t - a.t >= 60, windowSeconds > 0 else { return nil }
    let rise = Double(max(0, b.pct - a.pct)) / 100
    return rise / ((b.t - a.t) / windowSeconds)
}

/// Shimmer speed multiplier for a usage pace, following the slope both ways: 0.5x + pace,
/// so a flat or barely rising reading is slow (0.5x), an even pace is 1.5x, and the speed
/// keeps climbing with the slope up to 3x (pace 2.5, 50%/h on a 5-hour session).
func shimmerSpeed(pace: Double?) -> Double {
    guard let p = pace else { return 1 }
    return min(3.0, max(0.5, 0.5 + p))
}

/// Time of the most recent reading within `within` seconds of `now` that rose above the one
/// before it, or nil when usage did not rise in that span.
func activityRiseTime(_ pts: [HistoryPoint], now: Double, within: Double) -> Double? {
    guard pts.count >= 2 else { return nil }
    for i in stride(from: pts.count - 1, through: 1, by: -1) {
        guard now - pts[i].t <= within else { return nil }
        if pts[i].pct > pts[i - 1].pct { return pts[i].t }
    }
    return nil
}
