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
        /// Nil means monthly. On a weekly limit the "dollars" in this file are percent of it.
        public var plan: PlanKind? = nil
        public var planName: String? = nil
        public var weekly: WeeklyDetails? = nil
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
        /// The dollars cover a week, not a month.
        public var weekly: Bool? = nil

        public init(since: String, monthDollars: Double, todayDollars: Double, scannedAt: Date, unpricedModels: [String]?) {
            self.since = since; self.monthDollars = monthDollars; self.todayDollars = todayDollars
            self.scannedAt = scannedAt; self.unpricedModels = unpricedModels
        }

        public static func build(report r: LocalReport, today: String, since: String) -> LoggedInfo {
            let month = r.days.filter { $0.date >= since && $0.date <= today }.reduce(0) { $0 + $1.dollars }
            return LoggedInfo(since: since, monthDollars: month, todayDollars: r.dollars(on: today) ?? 0, scannedAt: r.at,
                              unpricedModels: (r.unpricedModels ?? []).isEmpty ? nil : r.unpricedModels)
        }

        /// "Logged cost (est.): $2,605 this month, $113 today (some models unpriced: claude-x)"
        public var line: String {
            var s = "Logged cost (est.): \(Money.whole(Rounded.whole(monthDollars))) this \(weekly == true ? "week" : "month"), \(Money.whole(Rounded.whole(todayDollars))) today"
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
    /// The popover's list, in order, for the account's plan.
    public var rows: [Row]? = nil
    public struct Row: Codable, Equatable, Sendable {
        public var label: String
        public var value: String
        public init(_ label: String, _ value: String) { self.label = label; self.value = value }
    }
    /// First run (no reading yet): this month's counted workdays and today, so the popover can
    /// draw the comp's gray placeholder bars before the cap is known.
    public var firstRunDays: [String]? = nil
    public var firstRunToday: String? = nil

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
            d.noteLines = ["\(Brand.name) reads your limit from Claude Code\u{2019}s sign-in."]
            let resets = Reading(takenAt: now, usedDollars: 0, limitDollars: 0, source: "").cycleResetsAt
            let days = cal.cycleWorkdays(resetsAt: resets) ?? []
            let n = days.count
            d.caption = "\(n) workdays this month"
            if !days.isEmpty { d.firstRunDays = days; d.firstRunToday = cal.clock(now).date }
            d.workdaysLeft = "\(n) this cycle"
            d.notice = FirstRun.notice(lastError: file.fetch.lastError, attempted: file.fetch.lastAttemptAt != nil)
            return Status(app: Brand.name, version: Brand.version, generatedAt: now, state: "noData", stale: true,
                          lastError: file.fetch.lastError, menuText: "\u{2013}", reading: nil, today: nil, plan: nil,
                          display: d, line: "Claude budget: no reading yet (is \(Brand.name).app running?)", row: nil,
                          settings: info)
        }
        let resets = r.cycleResetsAt
        let failedSince = file.fetch.lastError != nil && (file.fetch.lastAttemptAt ?? .distantPast) > r.takenAt
        let stale = now.timeIntervalSince(r.takenAt) > staleAfter || failedSince

        let week = r.isWeekly ? WeeklyUse.build(reading: r, history: history, calendar: cal, now: now) : nil
        let before: (dollars: Double, basis: SpendBasis) = week.map { ($0.usedBeforeToday, $0.basis) }
            ?? SpendBeforeToday.find(history: history.filter { $0.plan != .weekly }, reading: r, calendar: cal, localToday: localToday, now: now)
        let baseline = settings.baseline.flatMap { b in
            abs(b.resetsAt.timeIntervalSince(resets)) < 60 && b.setAt >= week?.cycle.start ?? .distantPast ? b : nil
        }
        let clock = cal.clock(now)
        let workdays = now >= resets ? [] : week?.cycle.days ?? cal.cycleWorkdays(resetsAt: resets) ?? []
        var inputs = PlanInputs(cap: r.limitDollars, workdays: workdays, today: clock.date,
                                dayFraction: week?.cycle.dayFraction(now) ?? cal.dayFraction(hours: clock.hours, on: clock.date),
                                spendBeforeToday: before.dollars, spendNow: r.usedDollars,
                                baseline: baseline, autoRepace: settings.autoRepace,
                                halfDays: cal.halfWorkdays(workdays))
        if let week {
            inputs.weights = week.cycle.weights
            inputs.unit = .percent
        }
        var p = Plan.compute(inputs)
        if let week {
            p.weekShare = week.cycle.weekTotal > 0 ? r.limitDollars / week.cycle.weekTotal : 0
            p.earlyReset = week.earlyReset
            p.cycleEnd = week.cycle.dates.last
            p.firstDay = week.earlyReset == nil && cal.clock(week.cycle.weekStart).date == clock.date
            // Past the reset, the last reading says nothing about the new week.
            if now >= resets { p.capUsedUp = false }
        }

        let start = cal.clock(week?.cycle.weekStart ?? cal.cycleStart(resetsAt: resets)).date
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
        display.rows = rows(r, display)
        let pastSpends = ChatLine.pastSpends(plan: p, series: series)
        let chat = ChatLine.build(plan: p, words: words, pastSpends: pastSpends, stale: stale,
                                  ageMinutes: Int(now.timeIntervalSince(r.takenAt) / 60), scheme: settings.scheme)

        return Status(
            app: Brand.name, version: Brand.version, generatedAt: now, state: state, stale: stale,
            lastError: file.fetch.lastError, menuText: words.menuText(stale: stale),
            reading: .init(takenAt: r.takenAt, ageMinutes: Int(now.timeIntervalSince(r.takenAt) / 60), source: r.source,
                           usedDollars: r.usedDollars, limitDollars: r.limitDollars, resetsAt: resets, note: r.note,
                           plan: r.plan, planName: r.planName, weekly: r.weekly),
            today: today, plan: p, display: display, line: chat.text, row: chat.row, settings: info)
    }

    /// The popover's list. A weekly account's other limits appear only when it reports them.
    static func rows(_ r: Reading, _ d: Display) -> [Display.Row] {
        let tail = [Display.Row("Resets", d.resets), .init("Reading", d.reading)]
        guard r.isWeekly else { return [.init("Cap used", d.capUsed), .init("Workdays left", d.workdaysLeft)] + tail }
        let pct = { (v: Double) in Amount(percent: true).whole(v) }
        var out = [Display.Row("Weekly limit used", d.capUsed)]
        out += (r.weekly?.models ?? []).map { .init("\($0.name) limit used", pct($0.percent)) }
        if let h = r.weekly?.fiveHourPercent { out.append(.init("5-hour limit used", pct(h))) }
        return out + [.init("Days left", d.workdaysLeft)] + tail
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
    /// Amounts in the plan's own unit, and its words for a day and for the cycle.
    var amt: Amount { Amount(plan) }
    var dayWord: String { p.isWeekly ? "day" : "workday" }
    var cycleWord: String { p.isWeekly ? "week" : "month" }

    /// On a week, every percentage labeled "today" is a share of today's budget, from the
    /// unrounded amounts. The same amount as a share of the week always says "of your week".
    public var todayUsedPercent: Int { Self.todayUsed(p) }
    var todayLeftPercent: Int { max(0, 100 - todayUsedPercent) }
    static func todayUsed(_ p: PlanResult) -> Int {
        guard let a = p.allowance, a > 0 else { return 0 }
        return Rounded.whole(p.spentToday / a * 100)
    }
    /// "8% of your week", or "<1% of your week" for a sliver.
    static func ofWeek(_ v: Double) -> String {
        let n = Rounded.whole(v)
        return (n == 0 && v > 0.005 ? "<1%" : "\(n)%") + " of your week"
    }
    /// Past the reset, with no reading of the new week yet.
    var weekOver: Bool { p.isWeekly && now >= resetsAt }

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
        case .behind: return p.workdaysDelta < 0 && w != "0.0" ? "\(w) \(dayWord)s behind pace" : "behind pace"
        case .ahead, .farAhead:
            // Always a count, and never more workdays ahead than the month has left.
            // Past the workdays left, the count is the workdays left, written as the Workdays
            // left row writes it ("10.5", "10").
            if p.workdaysDelta > p.workdaysLeft + 1e-9 {
                let left = Rounded.workdaysLeft(max(0, p.workdaysLeft))
                return left == "0" ? "far ahead of pace" : "\(left) \(dayWord)s ahead of pace"
            }
            if p.workdaysDelta > 0 && w != "0.0" { return "\(w) \(dayWord)s ahead of pace" }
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
        if p.isWeekly {
            if p.mode == .autoWentOver { return "over by \(Self.ofWeek(p.spentToday - (p.allowance ?? 0)))" }
            return weekAutoPace
        }
        let mark = Rounded.whole(p.paceMarkDollars ?? 0)
        if p.mode == .autoWentOver { return "\(amt.whole(t.spent - t.allowance)) over" }
        switch p.state {
        case .behind: return byDollars(mark - t.spent, "behind pace")
        case .ahead, .farAhead: return byDollars(t.spent - mark, "ahead of pace")
        case .onPace: return "on pace"
        }
    }

    /// "$3 ahead of pace", or the words alone when the gap rounds to nothing (the state comes
    /// from the Today row's cells, so a gap of under a dollar can still be a cell).
    func byDollars(_ n: Int, _ words: String) -> String { n > 0 ? "\(amt.whole(n)) \(words)" : words }

    /// Auto re-pace on a week: today's use against this hour's mark, in days, as the other
    /// weekly states say it (a percentage here could be read as today's or the week's).
    var weekAutoPace: String {
        guard p.state != .onPace else { return "on pace" }
        let share = p.share > 0 ? p.share : 1
        let w = Rounded.workdays((p.spentToday - (p.paceMarkDollars ?? 0)) / share)
        let way = p.state == .behind ? "behind" : "ahead of"
        return w == "0.0" ? "\(way) pace" : "\(w) days \(way) pace"
    }

    /// The chat line's form of the auto re-pace words: "$12 behind pace", "$5 over today".
    var shortAutoWords: String {
        guard let t = rt else { return "on pace" }
        if p.isWeekly { return p.mode == .autoWentOver ? "over today\u{2019}s budget" : weekAutoPace }
        let mark = Rounded.whole(p.paceMarkDollars ?? 0)
        if p.mode == .autoWentOver { return "\(amt.whole(t.spent - t.allowance)) over today" }
        switch p.state {
        case .behind: return byDollars(mark - t.spent, "behind pace")
        case .ahead, .farAhead: return byDollars(t.spent - mark, "ahead of pace")
        case .onPace: return "on pace"
        }
    }

    /// The neutral line under the auto re-pace words.
    var autoNote: String? {
        guard p.autoRepace, p.mode != .even else { return nil }
        let was = amt.whole(Rounded.whole(p.originalShare))
        if p.isWeekly {
            if p.mode == .autoWentOver { return "From tomorrow, \(Self.ofWeek(p.futureShare)) \u{2022} plan was \(was)" }
            // A day cut short by the reset has a smaller budget, so the full day's share is named.
            let full = p.weight(p.today) >= 1
            return "\(full ? "Today" : "A full day") is \(Self.ofWeek(p.share)) \u{2022} plan was \(was)"
        }
        if p.mode == .autoWentOver { return "\(amt.whole(Rounded.whole(p.futureShare))) a day from tomorrow \u{2022} plan was \(was)" }
        // The line above already says "of $<share>", so the share is not said twice.
        let share = amt.whole(Rounded.whole(p.share))
        if let t = rt, amt.whole(t.allowance) == share { return "plan was \(was)" }
        return "\(share) a day \u{2022} plan was \(was)"
    }

    public var nextWorkday: String? { p.futureWorkdays.first }

    public func menuText(stale: Bool) -> String {
        // On a week the number is always the share of today left, so a day off has none.
        if weekOver || (p.isWeekly && rt == nil && !p.capUsedUp) { return "\u{2013}" }
        var s: String
        if p.capUsedUp { s = amt.whole(0) }
        else if let t = rt { s = p.isWeekly ? "\(todayLeftPercent)%" : amt.whole(max(0, t.left)) }
        else { s = amt.whole(Rounded.whole(p.futureBudgets.first ?? p.share)) }
        if stale { s += "?" }
        return s
    }

    public func display(stale: Bool, reading r: Reading, failedSince: Bool, baseline: Baseline?,
                        signInExpired: Bool = false) -> Display {
        var d = Display.empty
        d.capUsed = p.isWeekly ? amt.whole(r.usedDollars) : Fmt.capUsed(used: r.usedDollars, limit: r.limitDollars)
        d.workdaysLeft = Rounded.workdaysLeft(p.workdaysLeft)
        d.resets = Fmt.reset(resetsAt, tz: calendar.timeZone)

        if p.capUsedUp {
            d.headline = "\(amt.whole(0)) left this \(cycleWord)"
            // No share left: the pace phrase alone (the cap and the reset are in the rows below).
            // The whole rest of the month is spent, so it is ahead by every workday left.
            let left = Rounded.workdaysLeft(max(0, p.workdaysLeft))
            d.paceLines = [left == "0" ? "far ahead of pace" : "\(left) \(dayWord)s ahead of pace"]
            d.todayLabel = "Today \u{2022} \(p.isWeekly ? "weekly limit" : "monthly cap") used up"
        } else if p.beforeFirstWorkday, let next = nextWorkday {
            let share = amt.whole(Rounded.whole(p.share))
            d.headline = "\(share) on \(Fmt.day(next))"
            d.noteLines = ["New \(cycleWord) started \u{2022} next \(dayWord) \(Fmt.day(next))"]
            d.todayLabel = "Next \(dayWord) \(Fmt.day(next)) \u{2022} \(amt.whole(0)) of \(share)"
        } else if let t = rt {
            if p.isWeekly {
                let left = (p.allowance ?? 0) - p.spentToday
                d.headline = "\(todayLeftPercent)% of today left"
                d.paceLines = [todayLeftPercent == 0 ? paceWords : "\(Self.ofWeek(left)) \u{2022} \(paceWords)"]
                d.todayLabel = "Today \(todayUsedPercent)% used"
                if t.carry > 0 { d.todayLabel += " \u{2022} incl. \(t.carry)% of week carried over" }
            } else {
                d.headline = "\(amt.whole(max(0, t.left))) left today"
                // "of $54 • on pace": today's share and the pace phrase, in every state. The
                // headline already says "today", and the Today caption has spent of share.
                d.paceLines = ["of \(amt.whole(t.allowance)) \u{2022} \(paceWords)"]
                d.todayLabel = "Today \(amt.whole(t.spent)) of \(amt.whole(t.allowance))"
                if t.carry > 0 { d.todayLabel += " \u{2022} incl. \(amt.whole(t.carry)) carried over" }
            }
            if p.autoRepace, let n = autoNote { d.noteLines = [n] }
            // The time label goes with the tick: shown whenever the pace mark is, re-paced or not.
            d.paceTimeLabel = p.paceMarkDollars == nil ? nil : Fmt.clock(now, tz: calendar.timeZone)
        } else if let next = nextWorkday {
            let amount = amt.whole(Rounded.whole(p.futureBudgets.first ?? p.share))
            d.headline = "\(amount) on \(Fmt.day(next))"
            d.paceLines = [paceWords]
            d.todayLabel = "Next \(dayWord) \(Fmt.day(next)) \u{2022} \(amt.whole(0)) of \(amount)"
            if p.isWeekly {
                // The headline's percentage is a share of the week, so the line under it says so.
                d.paceLines = ["of your week \u{2022} \(paceWords)"]
                d.todayLabel = "\(Fmt.day(next)) \u{2022} \(Self.ofWeek(p.futureBudgets.first ?? p.share)) planned"
            }
        } else {
            d.headline = "\(cycleWord.prefix(1).uppercased() + cycleWord.dropFirst()) done"
            d.noteLines = [weekOver ? "Reset \(d.resets) \u{2022} waiting for a new reading" : "Resets \(d.resets)"]
        }

        if p.beforeFirstWorkday, let next = nextWorkday {
            d.caption = "\(p.isWeekly ? String(p.workdaysTotal) : Rounded.workdaysLeft(p.workdaysWeight)) \(dayWord)s \u{2022} first is \(Fmt.day(next)) \u{2022} height is each day\u{2019}s share"
        } else if let e = p.earlyReset {
            d.caption = "Limit reset early, \(e) \u{2022} fresh count"
        } else if weekOver {
            d.caption = ""
        } else {
            // A week counts calendar days, the partial ones included; a month counts half days as 0.5.
            let total = p.isWeekly ? String(p.workdaysTotal) : Rounded.workdaysLeft(p.workdaysWeight)
            let halfNote = (p.halfDays ?? []).contains(p.today) ? " \u{2022} half day, ends \(Fmt.hour(calendar.halfDayEnd))" : ""
            let futureLeft = Rounded.workdaysLeft(p.futureWorkdays.reduce(0) { $0 + p.weight($1) })
            let lead = p.workdayIndex.map { "\(p.isWeekly ? "Day" : "Workday") \($0) of \(total)\(halfNote)" } ?? "Day off \u{2022} \(futureLeft) \(dayWord)s left"
            if !halfNote.isEmpty && p.mode != .repaced {
                // A half day: the caption keeps "Workday N of M • half day, ends 12:30 PM" and drops
                // its ending so it fits the 308 pt line (an auto re-pace still shows "plan was" above).
                d.caption = lead
            } else {
            switch p.mode {
            case .repaced:
                d.caption = "\(lead) \u{2022} re-paced \(baseline.map { Fmt.monthDay($0.date) } ?? "")"
                d.captionUndo = true
            case .autoEndOfDay:
                // The end of the last workday: the midpoint of work hours if it was a half day.
                let lastHalf = (p.dayFraction >= 1 ? p.todayWeight : (p.pastWorkdays.last.map { p.weight($0) } ?? 1)) == 0.5
                let endHour = lastHalf ? calendar.halfDayEnd : calendar.hours.end
                // Short enough for the popover's 308 pt line: "5 PM" on the hour, the date without "on".
                d.caption = "\(lead) \u{2022} auto re-paced \(Fmt.shortHour(endHour)) \(lastWorkdayPhrase.replacingOccurrences(of: "on ", with: ""))"
            case .autoWentOver:
                d.caption = "\(lead) \u{2022} auto re-paced, today went over"
            case .autoTurnedOn:
                d.caption = "\(lead) \u{2022} auto re-paced when turned on"
            case .even:
                d.caption = "\(lead) \u{2022} height is each day\u{2019}s \(p.isWeekly ? "use" : "spend")"
            }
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
    static func capPercent(used: Double, limit: Double) -> Int {
        let u = Rounded.whole(used), l = Rounded.whole(limit)
        guard l > 0 else { return 0 }
        let pct = Int((Double(u) / Double(l) * 100).rounded())
        return u < l ? min(pct, 99) : u > l ? max(pct, 101) : pct
    }

    public static func capUsed(used: Double, limit: Double) -> String {
        let u = Rounded.whole(used), l = Rounded.whole(limit)
        guard l > 0 else { return "\(Money.whole(u)) of \(Money.whole(l))" }
        let pct = capPercent(used: used, limit: limit)
        if u > l { return "\(Money.whole(u - l)) over \u{2022} \(pct)%" }
        return "\(Money.whole(u)) of \(Money.whole(l)) \u{2022} \(pct)%"
    }

    public static func day(_ iso: String) -> String {
        guard let d = WorkCalendar.parseISO(iso) else { return iso }
        return formatter("EEE MMM d", tz: utc).string(from: d)
    }

    /// "Fri".
    public static func weekday(_ iso: String) -> String {
        WorkCalendar.weekday(iso).map { Weekdays.short[$0 - 1] } ?? iso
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
    /// "5 PM" on the hour, "12:30 PM" otherwise (the auto re-pace caption, which must fit one line).
    public static func shortHour(_ h: Double) -> String {
        let s = hour(h)
        return s.replacingOccurrences(of: ":00 ", with: " ")
    }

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

extension Status {
    /// The logged cost line of `eevn status`. Nil on a weekly limit, where dollars stay in the
    /// This week window's labeled estimates.
    public var loggedLine: String? { plan?.isWeekly == true ? nil : logged?.line }
}
