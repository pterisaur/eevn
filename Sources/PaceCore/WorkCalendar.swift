import Foundation

/// The hours a workday's share of the budget fills in, local to `timeZone`.
public struct WorkHours: Codable, Equatable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double = 8, end: Double = 17) {
        self.start = start
        self.end = end
    }

    public static let standard = WorkHours()

    public var isValid: Bool { start >= 0 && end <= 24 && end > start }
}

/// Which calendar days count as workdays, and how far through one a moment is.
///
/// Ported from `scripts/tokentracker/extract.mjs` (monthWorkDays, denverClock,
/// monthlyExpectedPercent): a workday is a weekday that is not in `daysOff`, and
/// its share fills linearly between `hours.start` and `hours.end` local time.
public struct WorkCalendar: Sendable {
    public var timeZone: TimeZone
    public var hours: WorkHours
    public var daysOff: Set<String>
    /// Workdays that count as half of one: off from the midpoint of work hours.
    public var halfDays: Set<String>
    /// The regular days off each week, as Calendar weekdays (1 Sunday ... 7 Saturday).
    /// Saturday and Sunday unless set; holidays and added days off stack on top.
    public var regularDaysOff: Set<Int>

    public static let denver = TimeZone(identifier: "America/Denver")!
    /// The default regular days off: Saturday and Sunday.
    public static let weekend: Set<Int> = [1, 7]

    public init(timeZone: TimeZone = WorkCalendar.denver, hours: WorkHours = .standard, daysOff: Set<String> = [],
                halfDays: Set<String> = [], regularDaysOff: Set<Int> = WorkCalendar.weekend) {
        self.timeZone = timeZone
        self.hours = hours.isValid ? hours : .standard
        self.daysOff = daysOff
        self.halfDays = halfDays.subtracting(daysOff)
        self.regularDaysOff = WorkCalendar.validDaysOff(regularDaysOff)
    }

    /// Regular days off as given, or the weekend when the set is empty of real weekdays or
    /// leaves no workday at all (a week with no workdays would divide the cap by zero).
    public static func validDaysOff(_ days: Set<Int>) -> Set<Int> {
        let d = days.filter { (1...7).contains($0) }
        return d.count >= 7 ? weekend : d
    }

    /// A workday counts 1, a half day 0.5, anything else 0.
    public func weight(_ iso: String) -> Double {
        guard isWorkday(iso) else { return 0 }
        return halfDays.contains(iso) ? 0.5 : 1
    }

    /// Half days of the cycle that are workdays (for the plan math).
    public func halfWorkdays(_ days: [String]) -> Set<String> {
        Set(days.filter { halfDays.contains($0) })
    }

    /// When a half day's work ends: the midpoint of work hours.
    public var halfDayEnd: Double { hours.start + (hours.end - hours.start) / 2 }

    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    /// Calendar dates from `from` through `through`, inclusive (YYYY-MM-DD).
    public static func dates(from: String, through: String) -> [String] {
        guard let s = parseISO(from), let e = parseISO(through), s <= e else { return [] }
        return ICSImport.range(from, iso(e.addingTimeInterval(86400)))
    }

    static func iso(_ d: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: d)
        return iso(c.year!, c.month!, c.day!)
    }

    /// The first calendar date of the cycle (the 1st of the UTC month it starts in).
    public func cycleFirstDate(resetsAt: Date) -> String {
        Self.iso(cycleStart(resetsAt: resetsAt))
    }

    /// Local midnight at the start of a calendar date.
    public func dayStart(_ iso: String) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return local.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    public var local: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    public static func iso(_ y: Int, _ m: Int, _ d: Int) -> String {
        String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// The local calendar date (YYYY-MM-DD) and hour of day for a moment.
    public func clock(_ date: Date) -> (date: String, hours: Double) {
        let c = local.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return (Self.iso(c.year!, c.month!, c.day!), Double(c.hour!) + Double(c.minute!) / 60)
    }

    /// Midnight local time at the start of the day containing `date`.
    public func startOfDay(_ date: Date) -> Date {
        local.startOfDay(for: date)
    }

    /// How far through its own workday a moment is, 0...1, by the clock alone.
    public func dayFraction(hours h: Double) -> Double {
        max(0, min(1, (h - hours.start) / (hours.end - hours.start)))
    }

    /// The same for a given date: a half day's work ends at the midpoint of work hours.
    public func dayFraction(hours h: Double, on iso: String) -> Double {
        guard halfDays.contains(iso) else { return dayFraction(hours: h) }
        return max(0, min(1, (h - hours.start) / (halfDayEnd - hours.start)))
    }

    /// Not one of the regular days off (by default: not Saturday or Sunday).
    public func isWeekday(_ iso: String) -> Bool {
        guard Self.parseISO(iso) != nil else { return false }
        return !Self.isRegularDayOff(iso, regularDaysOff)
    }

    public func isWorkday(_ iso: String) -> Bool {
        isWeekday(iso) && !daysOff.contains(iso)
    }

    /// One of the regular days off (Calendar weekdays). Regular days off are never workdays
    /// and never days off of their own.
    public static func isRegularDayOff(_ iso: String, _ days: Set<Int> = WorkCalendar.weekend) -> Bool {
        guard let d = parseISO(iso) else { return false }
        return days.contains(utc.component(.weekday, from: d))
    }

    /// The Calendar weekday (1 Sunday ... 7 Saturday) of a YYYY-MM-DD date.
    public static func weekday(_ iso: String) -> Int? {
        parseISO(iso).map { utc.component(.weekday, from: $0) }
    }

    public static func parseISO(_ iso: String) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// The cycle starts one calendar month (UTC) before it resets, as in extract.mjs.
    public func cycleStart(resetsAt: Date) -> Date {
        Self.utc.date(byAdding: .month, value: -1, to: resetsAt)!
    }

    /// Workdays of the cycle. Like extract.mjs, they are only defined when the
    /// cycle starts on the 1st of a UTC month; otherwise nil (pace falls back to
    /// linear calendar time).
    public func cycleWorkdays(resetsAt: Date) -> [String]? {
        let start = cycleStart(resetsAt: resetsAt)
        let c = Self.utc.dateComponents([.year, .month, .day], from: start)
        guard c.day == 1 else { return nil }
        let range = Self.utc.range(of: .day, in: .month, for: start)!
        let days = range.map { Self.iso(c.year!, c.month!, $0) }.filter(isWorkday)
        return days.isEmpty ? nil : days
    }

    /// Share of the cycle's budget that should be spent by `at`, 0...1.
    public func expectedFraction(resetsAt: Date, at: Date) -> Double {
        let start = cycleStart(resetsAt: resetsAt)
        var frac = at.timeIntervalSince(start) / resetsAt.timeIntervalSince(start)
        if let days = cycleWorkdays(resetsAt: resetsAt) {
            if at >= resetsAt {
                frac = 1
            } else {
                let now = clock(at)
                let total = days.reduce(0) { $0 + weight($1) }
                let done = days.filter { $0 < now.date }.reduce(0) { $0 + weight($1) }
                let today = days.contains(now.date) ? weight(now.date) * dayFraction(hours: now.hours, on: now.date) : 0
                frac = total > 0 ? (done + today) / total : 0
            }
        }
        return max(0, min(1, frac))
    }

    /// The same number extract.mjs reports: a percent rounded to one decimal.
    public func expectedPercent(resetsAt: Date, at: Date) -> Double {
        (expectedFraction(resetsAt: resetsAt, at: at) * 1000).rounded() / 10
    }
}
