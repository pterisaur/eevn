import Foundation
import PaceCore

/// What the account limits: a monthly spend cap in dollars (Enterprise), or a weekly limit the
/// account reports only as a percentage (Max and similar plans).
public enum PlanKind: String, Codable, Sendable { case monthly, weekly }

/// What a weekly account reports beside the limit itself. Anything it did not report is nil or
/// left out, never shown as zero.
public struct WeeklyDetails: Codable, Equatable, Sendable {
    public struct Share: Codable, Equatable, Sendable {
        public var name: String
        public var percent: Double
        public init(name: String, percent: Double) { self.name = name; self.percent = percent }
    }
    public struct ExtraUsage: Codable, Equatable, Sendable {
        public var on: Bool
        public var usedDollars: Double?
        public var limitDollars: Double?
        public init(on: Bool, usedDollars: Double? = nil, limitDollars: Double? = nil) {
            self.on = on; self.usedDollars = usedDollars; self.limitDollars = limitDollars
        }
    }
    /// Each app's share of the weekly limit, on every device.
    public var apps: [Share]
    /// Limits for one model ("Fable"), percent used of that limit.
    public var models: [Share]
    public var fiveHourPercent: Double?
    public var extraUsage: ExtraUsage?

    public init(apps: [Share] = [], models: [Share] = [], fiveHourPercent: Double? = nil, extraUsage: ExtraUsage? = nil) {
        self.apps = apps; self.models = models; self.fiveHourPercent = fiveHourPercent; self.extraUsage = extraUsage
    }
}

/// One reading of the account's limit: dollars of a monthly cap or, on a weekly plan, percent
/// (`limitDollars` is then 100 and the "dollars" are points of the weekly limit).
public struct Reading: Codable, Equatable, Sendable {
    public var takenAt: Date
    public var usedDollars: Double
    public var limitDollars: Double
    /// "oauth": the account's own numbers. Files from before 0.4.0 can hold other names.
    public var source: String

    /// Where this reading came from, in words.
    public static func sourceLabel(_ source: String) -> String {
        source == "oauth" ? "the account" : "an earlier version of \(Brand.name)"
    }
    public var resetsAt: Date?
    /// Why this reading is not the account's full answer (e.g. it gave no dollar limit).
    public var note: String?
    /// Nil means monthly (a reading saved before weekly limits existed).
    public var plan: PlanKind? = nil
    public var weekly: WeeklyDetails? = nil
    /// The plan's name from the sign-in: "Max 20x", "Enterprise".
    public var planName: String? = nil

    public var isWeekly: Bool { plan == .weekly }

    public init(takenAt: Date, usedDollars: Double, limitDollars: Double, source: String, resetsAt: Date? = nil) {
        self.takenAt = takenAt
        self.usedDollars = usedDollars
        self.limitDollars = limitDollars
        self.source = source
        self.resetsAt = resetsAt
    }

    /// The account reports no reset for a monthly cap, so the cycle
    /// ends at the start of the next UTC month (5pm Denver on the last day) unless
    /// the source gave a reset time.
    public var cycleResetsAt: Date {
        if let resetsAt { return resetsAt }
        if isWeekly { return takenAt.addingTimeInterval(WeekCycle.length) }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c.dateInterval(of: .month, for: takenAt)!.end
    }
}

public struct FetchState: Codable, Equatable, Sendable {
    public var lastAttemptAt: Date?
    public var lastError: String?
    /// Which sign-in or file the last fetch used, its expiry and the HTTP status. Never the token.
    public var diagnostics: String?

    public init(lastAttemptAt: Date? = nil, lastError: String? = nil) {
        self.lastAttemptAt = lastAttemptAt
        self.lastError = lastError
    }
}

/// reading.json: the last good reading plus how the last attempt went.
public struct ReadingFile: Codable, Equatable, Sendable {
    public var reading: Reading?
    public var fetch: FetchState

    public init(reading: Reading? = nil, fetch: FetchState = FetchState()) {
        self.reading = reading
        self.fetch = fetch
    }
}

public struct HistoryEntry: Codable, Equatable, Sendable {
    public var t: Date
    public var used: Double
    public var limit: Double
    public var source: String
    /// Nil means monthly. Readings of different plans are never compared.
    public var plan: PlanKind? = nil
    /// Weekly: the reset this reading counted toward.
    public var resetsAt: Date? = nil

    public init(t: Date, used: Double, limit: Double, source: String) {
        self.t = t
        self.used = used
        self.limit = limit
        self.source = source
    }
}

/// Today's spend from Claude Code's local logs.
public struct LocalToday: Codable, Equatable, Sendable {
    public var date: String
    public var dollars: Double
    public var at: Date

    public init(date: String, dollars: Double, at: Date) {
        self.date = date
        self.dollars = dollars
        self.at = at
    }
}

public enum SpendBasis: String, Codable, Sendable {
    /// The last cap reading before midnight: exact.
    case history
    /// Cap now minus today's local Claude Code estimate (first day only).
    case localEstimate
    /// No earlier reading: today's spend counts from the first reading today.
    case firstReadingToday
    /// Weekly: no reading near midnight, so the account's use since the last known point is spread
    /// over the work hours in between.
    case spreadOverWorkHours
}

public enum SpendBeforeToday {
    /// Cap spend as of the start of today, and how it was found.
    public static func find(history: [HistoryEntry], reading: Reading, calendar: WorkCalendar,
                            localToday: LocalToday?, now: Date) -> (dollars: Double, basis: SpendBasis) {
        let dayStart = calendar.startOfDay(now)
        let cycleStart = calendar.cycleStart(resetsAt: reading.cycleResetsAt)
        let today = calendar.clock(now).date
        if dayStart <= cycleStart {
            return (0, .history)
        }
        if let last = history.last(where: { $0.t < dayStart && $0.t >= cycleStart }) {
            return (last.used, .history)
        }
        if let local = localToday, local.date == today {
            return (max(0, reading.usedDollars - local.dollars), .localEstimate)
        }
        if let first = history.first(where: { $0.t >= dayStart }) {
            return (first.used, .firstReadingToday)
        }
        return (reading.usedDollars, .firstReadingToday)
    }
}
