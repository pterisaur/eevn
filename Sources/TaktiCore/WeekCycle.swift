import Foundation
import PaceCore

/// One week of a weekly limit, from a reset to the next. The limit is spread over the work hours in
/// it, so a day the reset cuts short counts for the part of its work hours the week covers.
public struct WeekCycle: Sendable {
    public static let length: TimeInterval = 7 * 86400

    /// Where the current count began: the week's start, or the early reset when there was one.
    public var start: Date
    public var weekStart: Date
    public var resetsAt: Date
    public let calendar: WorkCalendar

    public init(resetsAt: Date, start: Date? = nil, calendar: WorkCalendar) {
        self.resetsAt = resetsAt
        weekStart = resetsAt.addingTimeInterval(-Self.length)
        self.start = start ?? weekStart
        self.calendar = calendar
    }

    /// The start of the week `now` is in, for a reset that may already have passed.
    public static func weekStart(resetsAt: Date, now: Date) -> Date {
        var end = resetsAt
        while end <= now { end = end.addingTimeInterval(length) }
        return end.addingTimeInterval(-length)
    }

    /// Every calendar date the week touches, its first and last included.
    public var dates: [String] {
        WorkCalendar.dates(from: calendar.clock(weekStart).date, through: calendar.clock(resetsAt.addingTimeInterval(-1)).date)
    }

    /// The part of a date's work hours between two moments, in hours of the day; nil when none.
    func window(_ iso: String, from a: Date, to b: Date) -> (lo: Double, hi: Double)? {
        guard calendar.isWorkday(iso) else { return nil }
        let s = calendar.clock(a), e = calendar.clock(b)
        guard iso >= s.date, iso <= e.date else { return nil }
        var lo = calendar.hours.start
        var hi = calendar.halfDays.contains(iso) ? calendar.halfDayEnd : calendar.hours.end
        if iso == s.date { lo = max(lo, s.hours) }
        if iso == e.date { hi = min(hi, e.hours) }
        return hi > lo + 1e-9 ? (lo, hi) : nil
    }

    func weight(_ iso: String, from a: Date) -> Double {
        window(iso, from: a, to: resetsAt).map { ($0.hi - $0.lo) / (calendar.hours.end - calendar.hours.start) } ?? 0
    }

    /// A date's share of a full day in the current count; 0 when it does not count.
    public func weight(_ iso: String) -> Double { weight(iso, from: start) }
    /// The same in the whole week, for the days before an early reset.
    public func weekWeight(_ iso: String) -> Double { weight(iso, from: weekStart) }

    /// The days that count, oldest first.
    public var days: [String] { dates.filter { weight($0) > 0 } }
    public var weights: [String: Double] { Dictionary(uniqueKeysWithValues: days.map { ($0, weight($0)) }) }
    /// The whole week in full days, early reset or not.
    public var weekTotal: Double { dates.reduce(0) { $0 + weekWeight($1) } }

    /// How far through its counted work hours a moment's date is, 0...1.
    public func dayFraction(_ now: Date) -> Double {
        let c = calendar.clock(now)
        guard let w = window(c.date, from: start, to: resetsAt) else { return 0 }
        return max(0, min(1, (c.hours - w.lo) / (w.hi - w.lo)))
    }
}

/// Each day's use of a weekly limit, worked out from the account's readings alone. Logs on this Mac
/// never enter it: they are in dollars and miss other devices.
public struct WeeklyUse: Sendable {
    public var cycle: WeekCycle
    /// Every date from the week's start through today.
    public var days: [DayPoint]
    public var usedBeforeToday: Double
    public var basis: SpendBasis
    /// "today at 10 AM" when the limit was reset before its time.
    public var earlyReset: String?

    /// A reading this much lower than the one before, and under half of it, is a reset: the account
    /// also corrects its numbers down by small amounts.
    static let resetDrop = 1.0
    /// Use between two readings further apart than this, over more than one day, is a guess per day.
    static let longGap: TimeInterval = 3 * 3600

    public static func build(reading r: Reading, history: [HistoryEntry], calendar cal: WorkCalendar, now: Date) -> WeeklyUse {
        let resets = r.cycleResetsAt
        var week = WeekCycle(resetsAt: resets, calendar: cal)
        var pts = history.filter { h in
            h.plan == .weekly && h.t >= week.weekStart && h.t <= now && (h.resetsAt.map { abs($0.timeIntervalSince(resets)) < 120 } ?? true)
        }.map { (t: $0.t, used: $0.used) }.sorted { $0.t < $1.t }
        if r.takenAt >= week.weekStart, pts.last.map({ $0.t < r.takenAt }) ?? true { pts.append((r.takenAt, r.usedDollars)) }

        var use: [String: Double] = [:]
        var prior: [String: Double] = [:]
        var guessed = Set<String>()
        var early: (at: Date, gap: TimeInterval)?
        // The limit starts at 0% when the week does.
        var last = (t: week.weekStart, used: 0.0)
        for p in pts {
            if last.used - p.used >= resetDrop, p.used < last.used / 2 {
                for (d, v) in use { prior[d, default: 0] += v }
                use = [:]
                early = (p.t, p.t.timeIntervalSince(last.t))
                last = (p.t, 0)
            }
            let delta = max(0, p.used - last.used)
            let parts = split(from: last.t, to: p.t, week)
            for (d, share) in parts { use[d, default: 0] += delta * share }
            if delta >= 0.5, parts.count > 1, p.t.timeIntervalSince(last.t) > longGap { guessed.formUnion(parts.map(\.0)) }
            last = p
        }
        if let early { week.start = early.at }

        let today = cal.clock(now).date
        let before = min(r.usedDollars, use.filter { $0.key < today }.reduce(0) { $0 + $1.value })
        let cut = early.map { cal.clock($0.at).date }
        let days = WorkCalendar.dates(from: cal.clock(week.weekStart).date, through: min(today, cal.clock(resets.addingTimeInterval(-1)).date)).map { d -> DayPoint in
            let old = cut.map { d < $0 } ?? false
            var p = DayPoint(date: d, dollars: d == today ? max(0, r.usedDollars - before) : (old ? prior[d] : use[d]) ?? 0, allowance: nil,
                             isWorkday: (old ? week.weekWeight(d) : week.weight(d)) > 0, estimated: guessed.contains(d), isToday: d == today)
            p.beforeReset = old
            p.weight = old ? week.weekWeight(d) : week.weight(d)
            return p
        }
        return WeeklyUse(cycle: week, days: days, usedBeforeToday: before, basis: guessed.contains(today) ? .spreadOverWorkHours : .history,
                         earlyReset: early.map { say($0.at, gap: $0.gap, today: today, cal) })
    }

    /// Shares of a stretch of time by date: by the work hours in it, or by the clock when it has none.
    static func split(from a: Date, to b: Date, _ week: WeekCycle) -> [(String, Double)] {
        let cal = week.calendar
        guard b > a else { return [(cal.clock(b).date, 1)] }
        let dates = WorkCalendar.dates(from: cal.clock(a).date, through: cal.clock(b).date)
        var parts = dates.compactMap { d in week.window(d, from: a, to: b).map { (d, $0.hi - $0.lo) } }
        if parts.isEmpty {
            parts = dates.compactMap { d in
                guard let s = cal.dayStart(d) else { return nil }
                let e = cal.local.date(byAdding: .day, value: 1, to: s)!
                let o = min(e, b).timeIntervalSince(max(s, a))
                return o > 0 ? (d, o) : nil
            }
        }
        let total = parts.reduce(0) { $0 + $1.1 }
        return total > 0 ? parts.map { ($0.0, $0.1 / total) } : [(cal.clock(b).date, 1)]
    }

    /// "today at 10 AM", "Sat at 10:05 AM"; only the day when no reading was close to it.
    static func say(_ at: Date, gap: TimeInterval, today: String, _ cal: WorkCalendar) -> String {
        let c = cal.clock(at)
        let day = c.date == today ? "today" : Fmt.weekday(c.date)
        return gap <= 30 * 60 ? "\(day) at \(Fmt.shortHour(c.hours))" : day
    }
}

/// Amounts as a plan shows them: "$27", or "8%" of the weekly limit.
public struct Amount: Sendable {
    public let percent: Bool
    public init(_ p: PlanResult) { percent = p.isWeekly }
    public init(percent: Bool) { self.percent = percent }

    public func whole(_ n: Int) -> String { percent ? "\(n)%" : Money.whole(n) }
    public func whole(_ d: Double) -> String { whole(Rounded.whole(d)) }
    /// One day's amount: "$61.20", "14%".
    public func full(_ d: Double) -> String { percent ? whole(d) : Money.full(d) }
}

public enum Tokens {
    /// "2.1M tokens" beside an amount: one decimal under 100 million.
    public static func short(_ n: Double) -> String {
        if n >= 999_500_000 { return String(format: "%.1fB", n / 1_000_000_000) }
        if n >= 99_950_000 { return String(format: "%.0fM", n / 1_000_000) }
        return row(n)
    }

    /// "478.0M", "0.4M", "12K", "950".
    public static func row(_ n: Double) -> String {
        if n >= 100_000 { return String(format: "%.1fM", n / 1_000_000) }
        if n >= 1_000 { return String(format: "%.0fK", n / 1_000) }
        return String(Int(n))
    }
}
