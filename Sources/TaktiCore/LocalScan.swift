import Foundation

/// Eevn's own scan of Claude Code's transcripts (`~/.claude/projects/**/*.jsonl`), so the model and project
/// breakdown needs no other app. Month to date, this Mac only: Claude Code and Cowork.
///
/// Claude Code writes one transcript line per content block, and every line of a message repeats the same
/// usage, so a message is counted once, by its `message.id`, across all files (a resumed session can copy
/// earlier messages into a new file). Lines with the model `<synthetic>` carry no real usage and are skipped.
extension LocalReport {
    public static var transcriptsRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    /// When the cap's current cycle began: a month before the account's reported reset when the
    /// reading has one (and it is still ahead), otherwise 00:00 UTC on the 1st of this UTC month.
    public static func cycleStart(reading: Reading?, now: Date) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        if let r = reading, r.isWeekly {
            return WeekCycle.weekStart(resetsAt: r.cycleResetsAt, now: now)
        }
        if let r = reading, r.cycleResetsAt > now, let s = utc.date(byAdding: .month, value: -1, to: r.cycleResetsAt) { return s }
        return utc.dateInterval(of: .month, for: now)!.start
    }

    /// Cowork's transcripts: Claude Code-format JSONL under each local session's own `.claude/projects`
    /// (`<acct>/<org>/local_<id>/.claude/projects` and `<acct>/<org>/agent/local_ditto_<id>/.claude/projects`).
    /// The walker skips dot folders, so `.claude` is part of each root rather than reached by walking.
    public static var coworkBase: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/local-agent-mode-sessions")
    }

    public static func coworkRoots(base: URL = coworkBase) -> [URL] {
        let fm = FileManager.default
        func dirs(_ u: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") && (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        }
        var out: [URL] = []
        for acct in dirs(base) {
            for org in dirs(acct) {
                var sessions = dirs(org).filter { $0.lastPathComponent.hasPrefix("local_") }
                sessions += dirs(org.appendingPathComponent("agent")).filter { $0.lastPathComponent.hasPrefix("local_ditto_") }
                for s in sessions {
                    let p = s.appendingPathComponent(".claude/projects")
                    if fm.fileExists(atPath: p.path) { out.append(p) }
                }
            }
        }
        return out
    }

    /// The label Cowork sessions get in the by-project list and the source split.
    public static let coworkName = "Cowork"
    public static let claudeCodeName = "Claude Code"

    /// Cycle-to-date spend from transcripts, or nil when the folders are missing or hold no usage this cycle.
    /// Days are split in `timeZone` (Eevn's setting). Use from the cycle's start up to the first local
    /// midnight after it (5 PM to midnight on the last day of the previous month in Denver) counts on the
    /// cycle's first date, the UTC date it starts on, as the daily series does.
    ///
    /// A message is counted once by `message.id`, across every root. Its LAST, largest row wins: Claude
    /// Code repeats identical usage on each line, while Cowork rewrites the message as it streams and
    /// only the final row carries the full `output_tokens`. Only usage fields, the model, the id, the
    /// timestamp and the working folder are read, never message text.
    public static func scan(root: URL = transcriptsRoot, coworkRoots extra: [URL]? = nil, now: Date = Date(),
                            timeZone: TimeZone, cycleStart: Date, weekly: Bool = false) -> LocalReport? {
        let fm = FileManager.default
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let monthStart = cycleStart
        let roots = [(root.resolvingSymlinksInPath(), false)] + (extra ?? coworkRoots()).map { ($0.resolvingSymlinksInPath(), true) }

        let day = DateFormatter()
        day.calendar = calendar
        day.timeZone = calendar.timeZone
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        // A month is the UTC one; a week starts at its own reset, on that local date.
        let firstDate = weekly ? day.string(from: cycleStart) : ISO8601DateFormatter.dateOnly.string(from: cycleStart)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        struct Row {
            var when: Date, model: String, input, output, read, written, w1h: Double
            var project: String, cowork: Bool
        }
        var rows: [String: Row] = [:]
        let marker = Data("\"usage\"".utf8)

        for (base, cowork) in roots {
            // Not .skipsHiddenFiles: Claude Code marks most project folders with the Finder hidden flag,
            // and that option skips those too (on one Mac it left out 27 of 34 folders). Only dot names are skipped.
            guard let walker = fm.enumerator(at: base, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                             options: []) else { continue }
            for case let url as URL in walker {
                if url.lastPathComponent.hasPrefix(".") {
                    // skipDescendants only on a folder: called after a file such as .DS_Store it skips the
                    // rest of the folder being walked.
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { walker.skipDescendants() }
                    continue
                }
                guard url.pathExtension == "jsonl" else { continue }
                let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                if let m = vals?.contentModificationDate, m < monthStart { continue }
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
                let folder = url.deletingLastPathComponent().lastPathComponent
                for slice in data.split(separator: 10) {
                    let line = Data(slice)
                    guard line.range(of: marker) != nil,
                          let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          let msg = obj["message"] as? [String: Any],
                          let id = msg["id"] as? String,
                          let model = msg["model"] as? String, model != "<synthetic>",
                          let usage = msg["usage"] as? [String: Any],
                          let stamp = obj["timestamp"] as? String,
                          let when = iso.date(from: stamp) ?? isoPlain.date(from: stamp),
                          when >= monthStart, when <= now else { continue }
                    let output = OAuthUsage.num(usage["output_tokens"]) ?? 0
                    if let old = rows[id], old.output > output { continue }
                    var w1h = 0.0
                    if let cc = usage["cache_creation"] as? [String: Any] { w1h = OAuthUsage.num(cc["ephemeral_1h_input_tokens"]) ?? 0 }
                    let isCowork = cowork || (obj["entrypoint"] as? String) == "local-agent"
                    let project = isCowork ? coworkName : ((obj["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? folder)
                    rows[id] = Row(when: rows[id]?.when ?? when, model: model,
                                   input: OAuthUsage.num(usage["input_tokens"]) ?? 0, output: output,
                                   read: OAuthUsage.num(usage["cache_read_input_tokens"]) ?? 0,
                                   written: OAuthUsage.num(usage["cache_creation_input_tokens"]) ?? 0,
                                   w1h: w1h, project: project, cowork: isCowork)
                }
            }
        }

        var perDayModel: [String: [String: Double]] = [:]
        var tokens: [String: Tokens] = [:]
        var byModel: [String: Double] = [:]
        var byProject: [String: Double] = [:]
        var bySource: [String: Double] = [:]
        var unpriced = Set<String>()
        for r in rows.values {
            let date = max(day.string(from: r.when), firstDate)
            tokens[date] = (tokens[date] ?? Tokens()) + Tokens(input: r.input, output: r.output, cacheRead: r.read, cacheWrite: r.written)
            guard let rate = ModelRates.rate(for: r.model, promptTokens: r.input + r.read + r.written) else {
                unpriced.insert(ModelRates.normalize(r.model))
                continue
            }
            let cost = rate.dollars(input: r.input, output: r.output, read: r.read, write5m: max(0, r.written - r.w1h), write1h: r.w1h)
            let name = ModelRates.normalize(r.model)
            perDayModel[date, default: [:]][name, default: 0] += cost
            byModel[name, default: 0] += cost
            byProject[r.project, default: 0] += cost
            bySource[r.cowork ? coworkName : claudeCodeName, default: 0] += cost
        }

        guard !tokens.isEmpty else { return nil }
        func items(_ d: [String: Double]) -> [Item] {
            d.map { Item(name: $0.key, dollars: $0.value) }.sorted { $0.dollars > $1.dollars }
        }
        let days = tokens.keys.sorted().map { date -> Day in
            let models = items(perDayModel[date] ?? [:])
            return Day(date: date, dollars: models.reduce(0) { $0 + $1.dollars }, models: models)
        }
        return LocalReport(at: now, days: days, models: items(byModel), projects: items(byProject), tokens: tokens,
                           unpricedModels: unpriced.isEmpty ? nil : unpriced.sorted(), sources: items(bySource), since: cycleStart)
    }
}
