import Foundation
import PaceCore

/// The one JSON shape for status.json and `eevn status --json`.
public struct Status: Codable, Equatable, Sendable {
    public struct ReadingInfo: Codable, Equatable, Sendable {
        public var takenAt: Date
        public var ageMinutes: Int
        public var source: String
        public var usedDollars: Double
        public var limitDollars: Double
        public var resetsAt: Date
        public var note: String?
    }

    public struct Today: Codable, Equatable, Sendable {
        public var date: String
        public var isWorkday: Bool
        /// Today's allowance: the plan share plus any carryover.
        public var allowanceDollars: Double?
        public var carryoverDollars: Double
        public var spentDollars: Double
        public var leftDollars: Double?
        public var allowanceUsedPercent: Double?
        public var spendBeforeTodayDollars: Double
        public var spentBasis: SpendBasis
    }

    public struct SettingsInfo: Codable, Equatable, Sendable {
        public var workHours: WorkHours
        public var timeZone: String
        public var daysOffThisCycle: [String]
        public var noWorkDaysFile: String?
        public var autoRepace: Bool
        public var holidayCalendar: String?
    }

    public var app: String
    public var version: String
    public var generatedAt: Date
    /// behind, onPace, ahead, farAhead, offDay, newMonth, capUsedUp, noData.
    public var state: String
    public var stale: Bool
    public var lastError: String?
    public var menuText: String
    public var reading: ReadingInfo?
    public var today: Today?
    /// The pace math: plan share, carryover, workdays behind or ahead, future budgets.
    public var plan: PlanResult?
    /// The popover's words, so the app and the CLI say the same thing.
    public var display: Display
    /// The chat line ("<dot> Claude budget: ...") and its one row.
    public var line: String
    public var row: String?
    public var settings: SettingsInfo
    /// Which source the last fetch used, the sign-in's expiry and the last HTTP status.
    public var diagnostics: String? = nil
    /// Logged cost (est.) from Claude Code's logs on this Mac, when a scan exists.
    public var logged: LoggedInfo? = nil
    /// Notification permission as the app last saw it: authorized, provisional, denied,
    /// notDetermined, or "error: ..." (nil until the app has asked).
    public var notifications: NotificationState? = nil

    public struct LoggedInfo: Codable, Equatable, Sendable {
        /// The cycle's first date; the month total counts from here.
        public var since: String
        public var monthDollars: Double
        public var todayDollars: Double
        public var scannedAt: Date
        /// Models with no published price, left out of the dollars.
        public var unpricedModels: [String]?

        public init(since: String, monthDollars: Double, todayDollars: Double, scannedAt: Date, unpricedModels: [String]?) {
            self.since = since; self.monthDollars = monthDollars; self.todayDollars = todayDollars
            self.scannedAt = scannedAt; self.unpricedModels = unpricedModels
        }

        public static func build(report r: LocalReport, today: String, since: String) -> LoggedInfo {
            let month = r.days.filter { $0.date >= since && $0.date <= today }.reduce(0) { $0 + $1.dollars }
            return LoggedInfo(since: since, monthDollars: month, todayDollars: r.dollars(on: today) ?? 0, scannedAt: r.at,
                              unpricedModels: (r.unpricedModels ?? []).isEmpty ? nil : r.unpricedModels)
        }

        /// "Logged cost (est.): $1,235 this month, $57 today (some models unpriced: claude-x)"
        public var line: String {
            var s = "Logged cost (est.): \(Money.whole(Rounded.whole(monthDollars))) this month, \(Money.whole(Rounded.whole(todayDollars))) today"
            if let u = unpricedModels, !u.isEmpty { s += " (some models unpriced: \(u.joined(separator: ", ")))" }
            return s
        }
    }

    public var paceState: PaceState { plan?.state ?? .onPace }
}

/// Every string the popover shows, built once from the plan.
public struct Display: Codable, Equatable, Sendable {
    public var headline: String
    /// Under the headline, in the pace color (the only pace words in the view).
    public var paceLines: [String]
    /// Under the headline, in secondary text (auto re-pace drift, new month, first run).
    public var noteLines: [String]
    public var caption: String
    /// The caption ends with an Undo link for a manual re-pace.
    public var captionUndo: Bool
    public var todayLabel: String
    /// The time label under the pace tick (none right after a re-pace).
    public var paceTimeLabel: String?
    public var notice: String?
    public var capUsed: String
    public var workdaysLeft: String
    public var resets: String
    public var reading: String

    public static let empty = Display(headline: "No reading yet", paceLines: [], noteLines: [], caption: "", captionUndo: false,
                                      todayLabel: "", paceTimeLabel: nil, notice: nil, capUsed: "\u{2013}",
                                      workdaysLeft: "\u{2013}", resets: "\u{2013}", reading: "Never")
}

public enum StatusBuilder {
    /// A reading older than this, or followed by a failed fetch, is stale.
    public static let staleAfter: TimeInterval = 20 * 60

    public static func build(file: ReadingFile, settings: Settings, history: [HistoryEntry],
                             localToday: LocalToday?, series: [DayPoint] = [], holidays: Set<String> = [],
                             calendarHalf: Set<String> = [], now: Date = Date()) -> Status {
        let cal = settings.calendar(now: now, holidays: holidays, calendarHalf: calendarHalf)
        var info = Status.SettingsInfo(workHours: cal.hours, timeZone: cal.timeZone.identifier, daysOffThisCycle: [],
                                       noWorkDaysFile: settings.noWorkDaysFile, autoRepace: settings.autoRepace,
                                       holidayCalendar: settings.holidayCalendarID)
        guard let r = file.reading else {
            var d = Display.empty
            d.noteLines = ["\(Brand.name) paces your monthly Claude cap."]
            let resets = Reading(takenAt: now, usedDollars: 0, limitDollars: 0, source: "").cycleResetsAt
            let n = cal.cycleWorkdays(resetsAt: resets)?.count ?? 0
            d.caption = "\(n) workdays this month \u{2022} height is each day\u{2019}s share"
            d.workdaysLeft = "\(n) this cycle"
            d.notice = FirstRun.notice(lastError: file.fetch.lastError, attempted: file.fetch.lastAttemptAt != nil)
            return Status(app: Brand.name, version: Brand.version, generatedAt: now, state: "noData", stale: true,
                          lastError: file.fetch.lastError, menuText: "\u{2013}", reading: nil, today: nil, plan: nil,
                          display: d, line: "Claude budget: no monthly cap reading yet (is \(Brand.name).app running?)", row: nil,
                          settings: info)
        }
        let resets = r.cycleResetsAt
        let failedSince = file.fetch.lastError != nil && (file.fetch.lastAttemptAt ?? .distantPast) > r.takenAt
        let stale = now.timeIntervalSince(r.takenAt) > staleAfter || failedSince

        let before = SpendBeforeToday.find(history: history, reading: r, calendar: cal, localToday: localToday, now: now)
        let baseline = settings.baseline.flatMap { abs($0.resetsAt.timeIntervalSince(resets)) < 60 ? $0 : nil }
        let clock = cal.clock(now)
        let workdays = now >= resets ? [] : (cal.cycleWorkdays(resetsAt: resets) ?? [])
        let p = Plan.compute(PlanInputs(cap: r.limitDollars, workdays: workdays, today: clock.date,
                                        dayFraction: cal.dayFraction(hours: clock.hours, on: clock.date),
                                        spendBeforeToday: before.dollars, spendNow: r.usedDollars,
                                        baseline: baseline, autoRepace: settings.autoRepace,
                                        halfDays: cal.halfWorkdays(workdays)))

        let start = cal.clock(cal.cycleStart(resetsAt: resets)).date
        let end = cal.clock(resets.addingTimeInterval(-1)).date
        info.daysOffThisCycle = cal.daysOff.filter { $0 >= start && $0 <= end && cal.isWeekday($0) }.sorted()

        let state: String
        if p.capUsedUp { state = "capUsedUp" }
        else if p.beforeFirstWorkday { state = "newMonth" }
        else if !p.isWorkday { state = "offDay" }
        else { state = p.state.rawValue }

        let today = Status.Today(
            date: clock.date, isWorkday: p.isWorkday,
            allowanceDollars: p.allowance.map(round2), carryoverDollars: round2(p.carryover),
            spentDollars: round2(p.spentToday), leftDollars: p.allowance.map { round2($0 - p.spentToday) },
            allowanceUsedPercent: p.allowance.flatMap { $0 > 0 ? (p.spentToday / $0 * 1000).rounded() / 10 : nil },
            spendBeforeTodayDollars: round2(before.dollars), spentBasis: before.basis)

        let words = Words(plan: p, calendar: cal, resetsAt: resets, now: now)
        var display = words.display(stale: stale, reading: r, failedSince: failedSince, baseline: baseline,
                                    signInExpired: file.fetch.lastError?.contains("sign-in has expired") == true)
        display.reading = Fmt.age(now.timeIntervalSince(r.takenAt))
        if r.source == "tokentracker" { display.reading += " \u{2022} \(TokenTrackerCache.label)" }
        if r.source == "snapshot" { display.reading += " \u{2022} CodexBar" }
        let pastSpends = series.filter { $0.date < clock.date && workdays.contains($0.date) }.map(\.dollars)
        let chat = ChatLine.build(plan: p, words: words, pastSpends: pastSpends, stale: stale,
                                  ageMinutes: Int(now.timeIntervalSince(r.takenAt) / 60), scheme: settings.scheme)

        return Status(
            app: Brand.name, version: Brand.version, generatedAt: now, state: state, stale: stale,
            lastError: file.fetch.lastError, menuText: words.menuText(stale: stale),
            reading: .init(takenAt: r.takenAt, ageMinutes: Int(now.timeIntervalSince(r.takenAt) / 60), source: r.source,
                           usedDollars: r.usedDollars, limitDollars: r.limitDollars, resetsAt: resets, note: r.note),
            today: today, plan: p, display: display, line: chat.text, row: chat.row, settings: info)
    }

    static func round2(_ d: Double) -> Double { (d * 100).rounded() / 100 }
}

/// The words for one plan, shared by the popover, the chat line and the CLI.
public struct Words: Sendable {
    public let plan: PlanResult
    public let calendar: WorkCalendar
    public let resetsAt: Date
    public let now: Date

    public init(plan: PlanResult, calendar: WorkCalendar, resetsAt: Date, now: Date) {
        self.plan = plan
        self.calendar = calendar
        self.resetsAt = resetsAt
        self.now = now
    }

    var p: PlanResult { plan }
    var rt: Rounded.Today? { Rounded.today(plan) }

    /// "1.0 workdays behind pace", "on pace", "5.6 workdays ahead of pace".
    public var paceWords: String {
        if p.autoRepace, p.isWorkday { return autoWords }
        return stateWords
    }

    /// The month's pace alone, never the auto re-pace dollars.
    var stateWords: String {
        let w = Rounded.workdays(p.workdaysDelta)
        switch p.state {
        case .onPace: return "on pace"
        case .behind: return p.workdaysDelta < 0 && w != "0.0" ? "\(w) workdays behind pace" : "behind pace"
        case .ahead, .farAhead:
            // Always a count, and never more workdays ahead than the month has left.
            // Past the workdays left, the count is the workdays left, written as the Workdays
            // left row writes it ("10.5", "10").
            if p.workdaysDelta > p.workdaysLeft + 1e-9 {
                let left = Rounded.workdaysLeft(max(0, p.workdaysLeft))
                return left == "0" ? "far ahead of pace" : "\(left) workdays ahead of pace"
            }
            if p.workdaysDelta > 0 && w != "0.0" { return "\(w) workdays ahead of pace" }
            return p.state == .farAhead ? "far ahead of pace" : "ahead of pace"
        }
    }

    /// The chat line's short form: "behind pace", "on pace", "ahead of pace" (the workday
    /// count stays in the panel and `eevn status`).
    public var shortPaceWords: String {
        if p.autoRepace, p.isWorkday { return shortAutoWords }
        switch p.state {
        case .onPace: return "on pace"
        case .behind: return "behind pace"
        case .ahead, .farAhead: return "ahead of pace"
        }
    }

    /// Auto re-pace: today's spend against today's allowance at this hour.
    var autoWords: String {
        guard let t = rt else { return "on pace" }
        let mark = Rounded.whole(p.paceMarkDollars ?? 0)
        if p.mode == .autoWentOver { return "\(Money.whole(t.spent - t.allowance)) over" }
        switch p.state {
        case .behind: return "\(Money.whole(mark - t.spent)) behind pace"
        case .ahead, .farAhead: return "\(Money.whole(t.spent - mark)) ahead of pace"
        case .onPace: return "on pace"
        }
    }

    /// The chat line's form of the auto re-pace words: "$12 behind pace", "$5 over today".
    var shortAutoWords: String {
        guard let t = rt else { return "on pace" }
        let mark = Rounded.whole(p.paceMarkDollars ?? 0)
        if p.mode == .autoWentOver { return "\(Money.whole(t.spent - t.allowance)) over today" }
        switch p.state {
        case .behind: return "\(Money.whole(mark - t.spent)) behind pace"
        case .ahead, .farAhead: return "\(Money.whole(t.spent - mark)) ahead of pace"
        case .onPace: return "on pace"
        }
    }

    /// The neutral line under the auto re-pace words.
    var autoNote: String? {
        guard p.autoRepace, p.mode != .even else { return nil }
        let was = Money.whole(Rounded.whole(p.originalShare))
        if p.mode == .autoWentOver { return "\(Money.whole(Rounded.whole(p.futureShare))) a day from tomorrow \u{2022} plan was \(was)" }
        // The line above already says "of $<share>", so the share is not said twice.
        let share = Money.whole(Rounded.whole(p.share))
        if let t = rt, Money.whole(t.allowance) == share { return "plan was \(was)" }
        return "\(share) a day \u{2022} plan was \(was)"
    }

    public var nextWorkday: String? { p.futureWorkdays.first }

    public func menuText(stale: Bool) -> String {
        var s: String
        if p.capUsedUp { s = "$0" }
        else if let t = rt { s = Money.whole(max(0, t.left)) }
        else { s = Money.whole(Rounded.whole(p.futureBudgets.first ?? p.share)) }
        if stale { s += "?" }
        return s
    }

    public func display(stale: Bool, reading r: Reading, failedSince: Bool, baseline: Baseline?,
                        signInExpired: Bool = false) -> Display {
        var d = Display.empty
        d.capUsed = Fmt.capUsed(used: r.usedDollars, limit: r.limitDollars)
        d.workdaysLeft = Rounded.workdaysLeft(p.workdaysLeft)
        d.resets = Fmt.reset(resetsAt, tz: calendar.timeZone)

        if p.capUsedUp {
            d.headline = "$0 left this month"
            // No share left: the pace phrase alone (the cap and the reset are in the rows below).
            // The whole rest of the month is spent, so it is ahead by every workday left.
            let left = Rounded.workdaysLeft(max(0, p.workdaysLeft))
            d.paceLines = [left == "0" ? "far ahead of pace" : "\(left) workdays ahead of pace"]
            d.todayLabel = "Today \u{2022} monthly cap used up"
        } else if p.beforeFirstWorkday, let next = nextWorkday {
            let share = Money.whole(Rounded.whole(p.share))
            d.headline = "\(share) on \(Fmt.day(next))"
            d.noteLines = ["New month started \u{2022} next workday \(Fmt.day(next))"]
            d.todayLabel = "Next workday \(Fmt.day(next)) \u{2022} $0 of \(share)"
        } else if let t = rt {
            d.headline = "\(Money.whole(max(0, t.left))) left today"
            // "of $54 • on pace": today's share and the pace phrase, in every state. The
            // headline already says "today", and the Today caption has spent of share.
            d.paceLines = ["of \(Money.whole(t.allowance)) \u{2022} \(paceWords)"]
            if p.autoRepace, let n = autoNote { d.noteLines = [n] }
            d.todayLabel = "Today \(Money.whole(t.spent)) of \(Money.whole(t.allowance))"
            if t.carry > 0 { d.todayLabel += " \u{2022} incl. \(Money.whole(t.carry)) carried over" }
            // The time label goes with the tick: shown whenever the pace mark is, re-paced or not.
            d.paceTimeLabel = p.paceMarkDollars == nil ? nil : Fmt.clock(now, tz: calendar.timeZone)
        } else if let next = nextWorkday {
            let amount = Money.whole(Rounded.whole(p.futureBudgets.first ?? p.share))
            d.headline = "\(amount) on \(Fmt.day(next))"
            d.paceLines = [paceWords]
            d.todayLabel = "Next workday \(Fmt.day(next)) \u{2022} $0 of \(amount)"
        } else {
            d.headline = "Month done"
            d.noteLines = ["Resets \(d.resets)"]
        }

        if p.beforeFirstWorkday, let next = nextWorkday {
            d.caption = "\(Rounded.workdaysLeft(p.workdaysWeight)) workdays \u{2022} first is \(Fmt.day(next)) \u{2022} height is each day\u{2019}s share"
        } else {
            let total = Rounded.workdaysLeft(p.workdaysWeight)
            let halfNote = p.todayWeight == 0.5 ? " \u{2022} half day, ends \(Fmt.hour(calendar.halfDayEnd))" : ""
            let futureLeft = Rounded.workdaysLeft(p.futureWorkdays.reduce(0) { $0 + p.weight($1) })
            let lead = p.workdayIndex.map { "Workday \($0) of \(total)\(halfNote)" } ?? "Day off \u{2022} \(futureLeft) workdays left"
            switch p.mode {
            case .repaced:
                d.caption = "\(lead) \u{2022} re-paced \(baseline.map { Fmt.monthDay($0.date) } ?? "")"
                d.captionUndo = true
            case .autoEndOfDay:
                // The end of the last workday: the midpoint of work hours if it was a half day.
                let lastHalf = (p.dayFraction >= 1 ? p.todayWeight : (p.pastWorkdays.last.map { p.weight($0) } ?? 1)) == 0.5
                let endHour = lastHalf ? calendar.halfDayEnd : calendar.hours.end
                d.caption = "\(lead) \u{2022} auto re-paced at \(Fmt.hour(endHour)) \(lastWorkdayPhrase)"
            case .autoWentOver:
                d.caption = "\(lead) \u{2022} auto re-paced when today went over"
            case .autoTurnedOn:
                d.caption = "\(lead) \u{2022} auto re-paced when turned on"
            case .even:
                d.caption = "\(lead) \u{2022} height is each day\u{2019}s spend"
            }
        }

        if stale {
            var n = "Last reading \(Fmt.age(now.timeIntervalSince(r.takenAt))), at \(Fmt.clockAMPM(r.takenAt, tz: calendar.timeZone))."
            if failedSince, signInExpired {
                n += " Claude Code\u{2019}s sign-in has expired; run Claude Code once to renew it."
            }
            d.notice = n
        }
        return d
    }

    /// "yesterday", or "on Fri Dec 11" when the last workday was not yesterday.
    var lastWorkdayPhrase: String {
        guard let last = p.pastWorkdays.last else { return "yesterday" }
        let today = calendar.clock(now).date
        if let t = WorkCalendar.parseISO(today), let l = WorkCalendar.parseISO(last), t.timeIntervalSince(l) <= 86401 {
            return "yesterday"
        }
        return "on \(Fmt.day(last))"
    }
}

public enum Fmt {
    static func formatter(_ f: String, tz: TimeZone) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.timeZone = tz
        d.dateFormat = f
        return d
    }

    static let utc = TimeZone(secondsFromGMT: 0)!

    /// "Mon Dec 14".
    /// Monthly cap used: "$786 of $1,000 \u{2022} 63%", or over the cap "$50 over \u{2022} 104%".
    /// The dollars are rounded for display first and the whole percent is worked out from those
    /// shown numbers. Below the cap it never reads 100%, and over it never reads 100% either.
    public static func capUsed(used: Double, limit: Double) -> String {
        let u = Rounded.whole(used), l = Rounded.whole(limit)
        guard l > 0 else { return "\(Money.whole(u)) of \(Money.whole(l))" }
        var pct = Int((Double(u) / Double(l) * 100).rounded())
        if u < l { pct = min(pct, 99) } else if u > l { pct = max(pct, 101) }
        if u > l { return "\(Money.whole(u - l)) over \u{2022} \(pct)%" }
        return "\(Money.whole(u)) of \(Money.whole(l)) \u{2022} \(pct)%"
    }

    public static func day(_ iso: String) -> String {
        guard let d = WorkCalendar.parseISO(iso) else { return iso }
        return formatter("EEE MMM d", tz: utc).string(from: d)
    }

    /// "Dec 14".
    public static func monthDay(_ iso: String) -> String {
        guard let d = WorkCalendar.parseISO(iso) else { return iso }
        return formatter("MMM d", tz: utc).string(from: d)
    }

    /// "Dec 31 at 5 PM", with minutes only when they are not zero.
    public static func reset(_ d: Date, tz: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let m = c.component(.minute, from: d)
        return formatter(m == 0 ? "MMM d 'at' h a" : "MMM d 'at' h:mm a", tz: tz).string(from: d)
    }

    /// "12:30" (the pace tick's time label).
    public static func clock(_ d: Date, tz: TimeZone) -> String { formatter("h:mm", tz: tz).string(from: d) }

    /// "1:12 PM".
    public static func clockAMPM(_ d: Date, tz: TimeZone) -> String { formatter("h:mm a", tz: tz).string(from: d) }

    /// "5:00 PM" from hours (17).
    public static func hour(_ h: Double) -> String {
        let hh = Int(h)
        let mm = Int(((h - Double(hh)) * 60).rounded())
        let f = hh % 12 == 0 ? 12 : hh % 12
        return "\(f):\(String(format: "%02d", mm)) \(hh < 12 || hh == 24 ? "AM" : "PM")"
    }

    /// "just now", "2 min ago", "3 hr ago".
    public static func age(_ seconds: TimeInterval) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        let h = m / 60
        if h < 48 { return "\(h) hr ago" }
        return "\(h / 24) days ago"
    }
}

public enum Money {
    /// "$1,234" from $10 up, "$9.50" below.
    public static func short(_ d: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = abs(d) >= 10 ? 0 : 2
        f.minimumFractionDigits = abs(d) >= 10 ? 0 : 2
        return f.string(from: NSNumber(value: d)) ?? "$\(d)"
    }

    public static func full(_ d: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: d)) ?? "$\(d)"
    }

    /// Whole dollars: "$1,011", "-$5".
    public static func whole(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        let s = f.string(from: NSNumber(value: abs(n))) ?? "\(abs(n))"
        return (n < 0 ? "-$" : "$") + s
    }
}
