import Foundation
import PaceCore

/// The popover's "Logged cost (est.)" numbers: today, a rolling 30 days, and cost by model,
/// estimated from Claude Code's and Cowork's logs on this Mac, plus "Other (chat, web, phone)": the
/// rest of this cycle's monthly cap used, which no log on this Mac covers.
public struct LoggedCost: Equatable, Sendable {
    public struct Model: Equatable, Sendable {
        public var name: String
        public var dollars: Double
        public var share: Double
    }

    public var today: Double
    public var last30: Double
    /// "Last 30 days", or with dates ("Last 30 days (Dec 6 to Jan 4)") when the window
    /// reaches back past the current month's start.
    public var last30Label: String
    public var models: [Model]
    /// Token totals over the last 30 days, when the logs carry them.
    public var tokens: LocalReport.Tokens?
    /// Today's tokens, when the logs carry them.
    public var todayTokens: LocalReport.Tokens? = nil
    /// Models the scan found with no published price; their cost is not in these figures.
    public var unpricedModels: [String] = []
    /// This cycle's logged dollars by where the work ran ("Claude Code", "Cowork").
    public var sources: [LocalReport.Item] = []
    /// This cycle's logged dollars, all sources.
    public var cycleLogged: Double = 0
    /// Monthly cap used this cycle minus `cycleLogged`, never below 0; nil without a cap reading.
    public var other: Double?
    /// No usage logged on this Mac this cycle: only the Other line is shown.
    public var localEmpty = false

    public static let otherLabel = "Other (chat, web, phone) (est.)"

    /// Cap used that no log on this Mac accounts for.
    public static func other(capUsed: Double, logged: Double) -> Double { max(0, capUsed - logged) }

    /// With a cap reading, Logged cost is never empty: no local report gives just the Other line.
    public static func build(report: LocalReport?, today: String, cycleStart: String, capUsed: Double?) -> LoggedCost? {
        guard let r = report else {
            guard let used = capUsed else { return nil }
            return LoggedCost(today: 0, last30: 0, last30Label: "Last 30 days", models: [], tokens: nil,
                              other: other(capUsed: used, logged: 0), localEmpty: true)
        }
        var lc = build(report: r, today: today, cycleStart: cycleStart)
        lc.cycleLogged = r.days.filter { $0.date >= cycleStart && $0.date <= today }.reduce(0) { $0 + $1.dollars }
        lc.sources = (r.sources ?? []).filter { $0.dollars > 0 }
        lc.other = capUsed.map { other(capUsed: $0, logged: lc.cycleLogged) }
        return lc
    }

    /// The visible note when some cost is missing.
    public static let unpricedNote = "(some models unpriced)"
    /// For the tooltip and VoiceOver: which models.
    public var unpricedDetail: String? {
        unpricedModels.isEmpty ? nil : "Not counted, no published price: " + unpricedModels.joined(separator: ", ")
    }

    /// "claude-opus-4-5-20251101" -> "Opus".
    public static func family(_ model: String) -> String {
        let m = model.lowercased()
        for f in ["opus", "sonnet", "haiku"] where m.contains(f) { return f.capitalized }
        return model
    }

    public static func build(report r: LocalReport, today: String, cycleStart: String) -> LoggedCost {
        let end = WorkCalendar.parseISO(today) ?? Date()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = utc.date(byAdding: .day, value: -29, to: end) ?? end
        let startISO = ISO8601DateFormatter.dateOnly.string(from: start)
        let window = r.days.filter { $0.date >= startISO && $0.date <= today }
        let total = window.reduce(0) { $0 + $1.dollars }
        var byFamily: [String: Double] = [:]
        let perDay = window.flatMap(\.models)
        for m in (perDay.isEmpty ? r.models : perDay) { byFamily[family(m.name), default: 0] += m.dollars }
        let sum = byFamily.values.reduce(0, +)
        let models = byFamily.map { Model(name: $0.key, dollars: $0.value, share: sum > 0 ? $0.value / sum : 0) }
            .sorted { $0.dollars > $1.dollars }
        // Dated only in the first week after a reset, when "last 30 days" could be read as
        // "this month" (Claude's call; the comp shows dates only after a reset).
        let weekIn = WorkCalendar.parseISO(cycleStart).flatMap { utc.date(byAdding: .day, value: 7, to: $0) }
            .map { ISO8601DateFormatter.dateOnly.string(from: $0) } ?? cycleStart
        let label = today < weekIn ?"Last 30 days (\(Fmt.monthDay(startISO)) to \(Fmt.monthDay(today)))" : "Last 30 days"
        return LoggedCost(today: r.dollars(on: today) ?? 0, last30: total, last30Label: label, models: models,
                          tokens: r.tokens.map { t in t.filter { $0.key >= startISO && $0.key <= today }.values.reduce(LocalReport.Tokens(), +) },
                          todayTokens: r.tokens.map { $0[today] ?? LocalReport.Tokens() },
                          unpricedModels: r.unpricedModels ?? [])
    }
}

extension ISO8601DateFormatter {
    static let dateOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()
}
