import Foundation

/// Takti's own scan of Claude Code's transcripts (`~/.claude/projects/**/*.jsonl`), so the model and project
/// breakdown no longer needs CodexBar installed. Month to date, this Mac only, Claude Code only.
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
        if let r = reading, r.cycleResetsAt > now, let s = utc.date(byAdding: .month, value: -1, to: r.cycleResetsAt) { return s }
        return utc.dateInterval(of: .month, for: now)!.start
    }

    /// Cycle-to-date spend from transcripts, or nil when the folder is missing or holds no usage this cycle.
    /// Days are split in `timeZone` (Takti's setting). Use from the cycle's start up to the first local
    /// midnight after it (5 PM to midnight on the last day of the previous month in Denver) counts on the
    /// cycle's first date, the UTC date it starts on, as the daily series does.
    public static func scan(root: URL = transcriptsRoot, now: Date = Date(), timeZone: TimeZone, cycleStart: Date) -> LocalReport? {
        let fm = FileManager.default
        let root = root.resolvingSymlinksInPath()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let monthStart = cycleStart
        let firstDate = ISO8601DateFormatter.dateOnly.string(from: cycleStart)
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                         options: []) else { return nil }
        // Not .skipsHiddenFiles: Claude Code marks most project folders with the Finder hidden flag,
        // and that option skips those too (on one Mac it left out 27 of 34 folders). Only dot names are skipped.

        let day = DateFormatter()
        day.calendar = calendar
        day.timeZone = calendar.timeZone
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var seen = Set<String>()
        var perDayModel: [String: [String: Double]] = [:]
        var tokens: [String: Tokens] = [:]
        var byModel: [String: Double] = [:]
        var byProject: [String: Double] = [:]
        var unpriced = Set<String>()
        let marker = Data("\"usage\"".utf8)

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
                      when >= monthStart, when <= now,
                      seen.insert(id).inserted else { continue }

                let input = OAuthUsage.num(usage["input_tokens"]) ?? 0
                let output = OAuthUsage.num(usage["output_tokens"]) ?? 0
                let read = OAuthUsage.num(usage["cache_read_input_tokens"]) ?? 0
                let written = OAuthUsage.num(usage["cache_creation_input_tokens"]) ?? 0
                var w1h = 0.0
                if let cc = usage["cache_creation"] as? [String: Any] { w1h = OAuthUsage.num(cc["ephemeral_1h_input_tokens"]) ?? 0 }
                let w5m = max(0, written - w1h)

                let date = max(day.string(from: when), firstDate)
                var t = tokens[date] ?? Tokens()
                t = t + Tokens(input: input, output: output, cacheRead: read, cacheWrite: written)
                tokens[date] = t

                guard let rate = ModelRates.rate(for: model, promptTokens: input + read + written) else {
                    unpriced.insert(ModelRates.normalize(model))
                    continue
                }
                let cost = rate.dollars(input: input, output: output, read: read, write5m: w5m, write1h: w1h)
                let name = ModelRates.normalize(model)
                perDayModel[date, default: [:]][name, default: 0] += cost
                byModel[name, default: 0] += cost
                let project = (obj["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? folder
                byProject[project, default: 0] += cost
            }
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
                           unpricedModels: unpriced.isEmpty ? nil : unpriced.sorted())
    }
}
