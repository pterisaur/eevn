import Foundation

/// Claude Code's own spend estimate from its local logs (see LocalScan).
/// It covers Claude Code on this Mac only: no claude.ai chat, no other machines.
public struct LocalReport: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var name: String
        public var dollars: Double
        public init(name: String, dollars: Double) { self.name = name; self.dollars = dollars }
    }

    public struct Day: Codable, Equatable, Sendable {
        public var date: String
        public var dollars: Double
        public var models: [Item]
    }

    public var at: Date
    public var days: [Day]
    public var models: [Item]
    public var projects: [Item]
    /// Token totals per day (input, output, cache reads, cache writes), when the logs carry them.
    public var tokens: [String: Tokens]?
    /// Models the scan found but has no published price for, so their dollars are left out.
    public var unpricedModels: [String]? = nil
    /// This cycle's dollars by where the work ran: "Claude Code" and "Cowork".
    public var sources: [Item]? = nil
    /// When the scanned cycle began. A report of another cycle or plan is not shown on a weekly limit.
    public var since: Date? = nil

    public struct Tokens: Codable, Equatable, Sendable {
        public var input: Double = 0
        public var output: Double = 0
        public var cacheRead: Double = 0
        public var cacheWrite: Double = 0
        public init(input: Double = 0, output: Double = 0, cacheRead: Double = 0, cacheWrite: Double = 0) {
            self.input = input; self.output = output; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite
        }
        public var total: Double { input + output + cacheRead + cacheWrite }
        public static func + (a: Tokens, b: Tokens) -> Tokens {
            Tokens(input: a.input + b.input, output: a.output + b.output, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite)
        }
    }

    public func dollars(on date: String) -> Double? { days.first { $0.date == date }?.dollars }

    /// Eevn's own transcript scan; nil when there are no transcripts to read.
    public static func run(timeZone: TimeZone, cycleStart: Date, weekly: Bool = false, now: Date = Date()) -> LocalReport? {
        scan(now: now, timeZone: timeZone, cycleStart: cycleStart, weekly: weekly)
    }
}
