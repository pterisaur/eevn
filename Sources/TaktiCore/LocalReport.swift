import Foundation

/// Claude Code's own spend estimate from local logs, as CodexBar's cost scan reports it
/// (`CodexBarCLI cost --provider claude --json --period month-to-date --group-by project`).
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

    public struct Tokens: Codable, Equatable, Sendable {
        public var input: Double = 0
        public var output: Double = 0
        public var cacheRead: Double = 0
        public var cacheWrite: Double = 0
        public init(input: Double = 0, output: Double = 0, cacheRead: Double = 0, cacheWrite: Double = 0) {
            self.input = input; self.output = output; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite
        }
        public static func + (a: Tokens, b: Tokens) -> Tokens {
            Tokens(input: a.input + b.input, output: a.output + b.output, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite)
        }
    }

    public func dollars(on date: String) -> Double? { days.first { $0.date == date }?.dollars }

    public static let cliPath = "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI"

    /// Takti's own transcript scan first; CodexBar's scan only when there are no transcripts to read.
    public static func run(timeZone: TimeZone, cycleStart: Date, now: Date = Date()) -> LocalReport? {
        scan(now: now, timeZone: timeZone, cycleStart: cycleStart) ?? runCodexBar()
    }

    static func runCodexBar() -> LocalReport? {
        guard FileManager.default.isExecutableFile(atPath: cliPath) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cliPath)
        p.arguments = ["cost", "--provider", "claude", "--json", "--period", "month-to-date", "--group-by", "project"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // A hung scan must not pile up: stop it after two minutes.
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        guard p.terminationStatus == 0 else { return nil }
        return parse(data, at: Date())
    }

    public static func parse(_ data: Data, at: Date) -> LocalReport? {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let claude = arr.first(where: { $0["provider"] as? String == "claude" }) ?? arr.first else { return nil }
        func items(_ v: Any?, name: String, cost: String) -> [Item] {
            ((v as? [[String: Any]]) ?? []).compactMap { d in
                guard let n = d[name] as? String, let c = OAuthUsage.num(d[cost]) else { return nil }
                return Item(name: n, dollars: c)
            }
        }
        var days: [Day] = []
        var byModel: [String: Double] = [:]
        var tokens: [String: Tokens] = [:]
        for d in (claude["daily"] as? [[String: Any]]) ?? [] {
            guard let date = d["date"] as? String else { continue }
            let models = items(d["modelBreakdowns"], name: "modelName", cost: "cost")
            for m in models { byModel[m.name, default: 0] += m.dollars }
            days.append(Day(date: date, dollars: OAuthUsage.num(d["totalCost"]) ?? 0, models: models))
            let t = Tokens(input: OAuthUsage.num(d["inputTokens"]) ?? 0, output: OAuthUsage.num(d["outputTokens"]) ?? 0,
                           cacheRead: OAuthUsage.num(d["cacheReadTokens"]) ?? 0, cacheWrite: OAuthUsage.num(d["cacheCreationTokens"]) ?? 0)
            if t.input + t.output + t.cacheRead + t.cacheWrite > 0 { tokens[date] = t }
        }
        var projects = items(claude["projects"], name: "name", cost: "totalCost")
        // Project rows carry their own daily lists; rebuild the day list from them if the top level has none.
        if days.isEmpty, let rows = claude["projects"] as? [[String: Any]] {
            var perDay: [String: Double] = [:]
            for row in rows {
                for d in (row["daily"] as? [[String: Any]]) ?? [] {
                    if let date = d["date"] as? String { perDay[date, default: 0] += OAuthUsage.num(d["totalCost"]) ?? 0 }
                }
                for m in items(row["modelBreakdowns"], name: "modelName", cost: "cost") { byModel[m.name, default: 0] += m.dollars }
            }
            days = perDay.keys.sorted().map { Day(date: $0, dollars: perDay[$0]!, models: []) }
        }
        projects.sort { $0.dollars > $1.dollars }
        let models = byModel.map { Item(name: $0.key, dollars: $0.value) }.sorted { $0.dollars > $1.dollars }
        return LocalReport(at: at, days: days.sorted { $0.date < $1.date }, models: models, projects: projects, tokens: tokens.isEmpty ? nil : tokens)
    }
}
