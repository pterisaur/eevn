import XCTest
@testable import TaktiCore

/// The transcript scan reads fixture folders only; the real `~/.claude/projects` is never touched.
final class LocalScanTests: XCTestCase {
    var utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    let now = ISO8601DateFormatter().date(from: "2026-12-15T18:00:00Z")!
    let dec1 = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!
    let denver = TimeZone(identifier: "America/Denver")!
    /// Every temp folder a test makes, deleted when it finishes.
    var made: [URL] = []

    override func tearDown() {
        for u in made { try? FileManager.default.removeItem(at: u) }
        made = []
        super.tearDown()
    }

    func line(id: String, model: String = "claude-opus-5-5", at: String = "2026-12-14T10:00:00.000Z",
              input: Int = 1000, output: Int = 2000, read: Int = 10000, written: Int = 4000, oneHour: Int = 1000,
              cwd: String = "/Users/x/Proj") -> String {
        """
        {"cwd":"\(cwd)","timestamp":"\(at)","message":{"id":"\(id)","model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(read),"cache_creation_input_tokens":\(written),"cache_creation":{"ephemeral_5m_input_tokens":\(written - oneHour),"ephemeral_1h_input_tokens":\(oneHour)}}}}
        """
    }

    func folder(_ files: [String: [String]]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString)")
        made.append(root)
        for (name, lines) in files {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        return root
    }

    func testOneMessageSplitAcrossThreeLinesCountsOnce() throws {
        let l = line(id: "msg_1")
        let root = try folder(["p/a.jsonl": [l, l, l]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.days.count, 1)
        XCTAssertEqual(r.days[0].date, "2026-12-14")
        XCTAssertEqual(r.days[0].dollars, 0.069, accuracy: 1e-9)
        XCTAssertEqual(r.models, [LocalReport.Item(name: "claude-opus-5-5", dollars: r.days[0].dollars)])
        XCTAssertEqual(r.tokens?["2026-12-14"], LocalReport.Tokens(input: 1000, output: 2000, cacheRead: 10000, cacheWrite: 4000))
    }

    /// Claude Code sets the Finder hidden flag on project folders; the scan must still read them.
    func testFolderWithTheHiddenFlagIsRead() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_1")], ".dot/b.jsonl": [line(id: "msg_2")],
                               ".DS_Store": ["x"], "q/c.jsonl": [line(id: "msg_3", at: "2026-12-15T09:00:00Z")]])
        var flag = URLResourceValues()
        flag.isHidden = true
        var dir = root.appendingPathComponent("p")
        try dir.setResourceValues(flag)
        XCTAssertEqual(try dir.resourceValues(forKeys: [.isHiddenKey]).isHidden, true)
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.days.map(\.date), ["2026-12-14", "2026-12-15"], "a dot file does not end the walk")
        XCTAssertEqual(r.days[0].dollars, 0.069, accuracy: 1e-9, "the flagged folder counts; the dot folder does not")
    }

    func testSameMessageInTwoFilesCountsOnce() throws {
        let l = line(id: "msg_1")
        let root = try folder(["p/a.jsonl": [l], "p/b.jsonl": [l]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.days[0].dollars, 0.069, accuracy: 1e-9)
    }

    func testDifferentMessagesAddUp() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_1"), line(id: "msg_2", at: "2026-12-15T09:00:00Z")]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.days.map(\.date), ["2026-12-14", "2026-12-15"])
        XCTAssertEqual(r.models[0].dollars, 0.138, accuracy: 1e-9)
    }

    func testLastMonthAndSyntheticAreSkipped() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_old", at: "2026-11-30T23:00:00Z"),
                                              line(id: "msg_syn", model: "<synthetic>"),
                                              line(id: "msg_ok")]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.days.count, 1)
        XCTAssertEqual(r.days[0].dollars, 0.069, accuracy: 1e-9)
    }

    func testUnknownModelIsListedNotPriced() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_1"), line(id: "msg_2", model: "claude-future-9")]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r.unpricedModels, ["claude-future-9"])
        XCTAssertEqual(r.days[0].dollars, 0.069, accuracy: 1e-9)
        XCTAssertEqual(r.tokens?["2026-12-14"]?.input, 2000)
    }

    func testHaikuLongPromptUsesTheHigherRates() throws {
        let short = line(id: "msg_s", model: "claude-haiku-5-5", input: 1000, output: 1000, read: 50000, written: 0, oneHour: 0)
        let long = line(id: "msg_l", model: "claude-haiku-5-5", input: 1000, output: 1000, read: 150000, written: 0, oneHour: 0)
        let r1 = try XCTUnwrap(LocalReport.scan(root: folder(["p/a.jsonl": [short]]), coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        let r2 = try XCTUnwrap(LocalReport.scan(root: folder(["p/a.jsonl": [long]]), coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertEqual(r1.days[0].dollars, (1000 * 0.10 + 1000 * 0.50 + 50000 * 0.01) / 1e6, accuracy: 1e-12)
        XCTAssertEqual(r2.days[0].dollars, (1000 * 0.50 + 1000 * 2.5 + 150000 * 0.05) / 1e6, accuracy: 1e-12)
    }

    /// Days split by Eevn's time zone, not the Mac's: 05:00 UTC Dec 14 is Dec 13 in Denver.
    func testDaysFollowTheGivenTimeZone() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_1", at: "2026-12-14T05:00:00.000Z")]])
        let inUTC = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        let inDenver = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: denver, cycleStart: dec1))
        XCTAssertEqual(inUTC.days.map(\.date), ["2026-12-14"])
        XCTAssertEqual(inDenver.days.map(\.date), ["2026-12-13"])
    }

    /// The cycle starts at 00:00 UTC Dec 1, 5 PM Nov 30 in Denver: that evening counts on Dec 1,
    /// and use before the reset is left out.
    func testCycleEveningCountsOnTheFirstDay() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_before", at: "2026-11-30T23:30:00.000Z"),   // 4:30 PM Nov 30 Denver
                                              line(id: "msg_evening", at: "2026-12-01T02:00:00.000Z"),  // 7 PM Nov 30 Denver
                                              line(id: "msg_dec1", at: "2026-12-01T18:00:00.000Z")]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: denver, cycleStart: dec1))
        XCTAssertEqual(r.days.map(\.date), ["2026-12-01"])
        XCTAssertEqual(r.days[0].dollars, 0.138, accuracy: 1e-9, "the evening and Dec 1, not the use before the reset")
    }

    /// The account's reported reset sets the cycle; without one it is the UTC month.
    func testCycleStartFromTheReading() {
        let mid = ISO8601DateFormatter().date(from: "2026-12-20T00:00:00Z")!
        let withReset = Reading(takenAt: now, usedDollars: 1, limitDollars: 10, source: "oauth", resetsAt: mid)
        XCTAssertEqual(LocalReport.cycleStart(reading: withReset, now: now), ISO8601DateFormatter().date(from: "2026-11-20T00:00:00Z")!)
        XCTAssertEqual(LocalReport.cycleStart(reading: nil, now: now), dec1)
        let noReset = Reading(takenAt: now, usedDollars: 1, limitDollars: 10, source: "oauth")
        XCTAssertEqual(LocalReport.cycleStart(reading: noReset, now: now), dec1)
        // A reading from before the reset: the new cycle, not the old one.
        let old = Reading(takenAt: ISO8601DateFormatter().date(from: "2026-11-28T00:00:00Z")!, usedDollars: 1, limitDollars: 10,
                          source: "oauth", resetsAt: dec1)
        XCTAssertEqual(LocalReport.cycleStart(reading: old, now: now), dec1)
    }

    /// Unpriced models reach Logged cost and the command line instead of a silent $0.
    func testUnpricedModelsAreShownNotSilent() throws {
        let root = try folder(["p/a.jsonl": [line(id: "msg_1", at: "2026-12-15T10:00:00.000Z"),
                                              line(id: "msg_2", model: "claude-future-9", at: "2026-12-15T11:00:00.000Z")]])
        let r = try XCTUnwrap(LocalReport.scan(root: root, coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        let lc = LoggedCost.build(report: r, today: "2026-12-15", cycleStart: "2026-12-01")
        XCTAssertEqual(lc.unpricedModels, ["claude-future-9"])
        XCTAssertEqual(lc.unpricedDetail, "Not counted, no published price: claude-future-9")
        XCTAssertEqual(LoggedCost.unpricedNote, "(some models unpriced)")
        let info = Status.LoggedInfo.build(report: r, today: "2026-12-15", since: "2026-12-01")
        XCTAssertEqual(info.line, "Logged cost (est.): $0 this month, $0 today (some models unpriced: claude-future-9)")
        let priced = Status.LoggedInfo(since: "2026-12-01", monthDollars: 2605.05, todayDollars: 113.36, scannedAt: now, unpricedModels: nil)
        XCTAssertEqual(priced.line, "Logged cost (est.): $2,605 this month, $113 today")
        let json = String(decoding: try JSON.encoder.encode(info), as: UTF8.self)
        XCTAssertTrue(json.contains("\"unpricedModels\""), json)
        XCTAssertTrue(json.contains("\"monthDollars\""), json)
    }

    func testDatedModelIdFindsItsRow() {
        XCTAssertEqual(ModelRates.normalize("claude-opus-4-5-20251101"), "claude-opus-4-5")
        XCTAssertEqual(ModelRates.normalize("claude-opus-5-5[1m]"), "claude-opus-5-5")
        XCTAssertNotNil(ModelRates.rate(for: "claude-fable-5-2", promptTokens: 0))
    }

    /// Reads the real transcripts, so it runs only when `TAKTI_PARITY_OUT` names a file to write the totals to.
    func testLiveScanWritesTotalsForParityCheck() throws {
        guard let out = Env.all["TAKTI_PARITY_OUT"] else { throw XCTSkip("set TAKTI_PARITY_OUT to run") }
        let started = Date()
        let r = try XCTUnwrap(LocalReport.scan(timeZone: .current, cycleStart: LocalReport.cycleStart(reading: nil, now: Date())))
        let seconds = Date().timeIntervalSince(started)
        let byModel = Dictionary(uniqueKeysWithValues: r.models.map { ($0.name, $0.dollars) })
        let byDay = Dictionary(uniqueKeysWithValues: r.days.map { ($0.date, $0.dollars) })
        let bySource = Dictionary(uniqueKeysWithValues: (r.sources ?? []).map { ($0.name, $0.dollars) })
        let obj: [String: Any] = ["models": byModel, "days": byDay, "unpriced": r.unpricedModels ?? [],
                                  "sources": bySource, "seconds": seconds]
        try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]).write(to: URL(fileURLWithPath: out))
    }

    func testEmptyOrMissingFolderGivesNil() throws {
        XCTAssertNil(LocalReport.scan(root: FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID())"), coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
        XCTAssertNil(LocalReport.scan(root: try folder(["p/a.jsonl": ["not json", "{\"x\":1}"]]), coworkRoots: [], now: now, timeZone: utc.timeZone, cycleStart: dec1))
    }
}
