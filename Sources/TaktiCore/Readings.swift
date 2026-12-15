import Foundation
import PaceCore

/// One reading of the Enterprise monthly cap, in dollars.
public struct Reading: Codable, Equatable, Sendable {
    public var takenAt: Date
    public var usedDollars: Double
    public var limitDollars: Double
    /// "oauth" (the account's own numbers), "tokentracker" (TokenTracker's cache) or
    /// "snapshot" (CodexBar's widget snapshot); the last two are a percentage x the cap.
    public var source: String

    /// Where this reading came from, in words.
    public static func sourceLabel(_ source: String) -> String {
        switch source {
        case "oauth": return "the account"
        case "tokentracker": return TokenTrackerCache.label
        default: return "CodexBar's snapshot"
        }
    }
    public var resetsAt: Date?
    /// Why this reading is not the account's full answer (e.g. why the snapshot fallback was used).
    public var note: String?

    public init(takenAt: Date, usedDollars: Double, limitDollars: Double, source: String, resetsAt: Date? = nil) {
        self.takenAt = takenAt
        self.usedDollars = usedDollars
        self.limitDollars = limitDollars
        self.source = source
        self.resetsAt = resetsAt
    }

    /// The account reports no reset for a monthly cap, so like CodexBar the cycle
    /// ends at the start of the next UTC month (5pm Denver on the last day) unless
    /// the source gave a reset time.
    public var cycleResetsAt: Date {
        if let resetsAt { return resetsAt }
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

    public init(t: Date, used: Double, limit: Double, source: String) {
        self.t = t
        self.used = used
        self.limit = limit
        self.source = source
    }
}

/// Today's spend from Claude Code's local logs, as CodexBar's cost scan reports it.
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
