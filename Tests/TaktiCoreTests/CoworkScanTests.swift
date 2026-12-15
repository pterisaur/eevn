import XCTest
@testable import TaktiCore

/// Cowork's transcripts, made-up data only: the real Application Support folder is never read.
final class CoworkScanTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-15T18:00:00Z")!
    let dec1 = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!
    var made: [URL] = []

    override func tearDown() {
        for u in made { try? FileManager.default.removeItem(at: u) }
        made = []
        super.tearDown()
    }

    func line(id: String, output: Int, entry: String? = "local-agent", cwd: String = "/sessions/abc/mnt/outputs") -> String {
        let ep = entry.map { "\"entrypoint\":\"\($0)\"," } ?? ""
        return """
        {\(ep)"cwd":"\(cwd)","timestamp":"2026-12-14T10:00:00.000Z","message":{"id":"\(id)","model":"claude-opus-4-7","usage":{"input_tokens":1000,"output_tokens":\(output),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}
        """
    }

    func write(_ root: URL, _ rel: String, _ lines: [String]) throws {
        let u = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try lines.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8)
    }

    /// A made-up local-agent-mode-sessions tree: one session, one ditto agent, a subagent file.
    func coworkTree() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("cowork-\(UUID().uuidString)")
        made.append(base)
        // A message streamed three times; output_tokens grows and only the last row is complete.
        try write(base, "acct/org/local_s1/.claude/projects/-sessions-abc/s1.jsonl",
                  [line(id: "m1", output: 10), line(id: "m1", output: 900), line(id: "m1", output: 2000)])
        try write(base, "acct/org/local_s1/.claude/projects/-sessions-abc/s1/subagents/a.jsonl",
                  [line(id: "m1", output: 2000), line(id: "m2", output: 500)])
        try write(base, "acct/org/agent/local_ditto_org/.claude/projects/-x/d.jsonl", [line(id: "m3", output: 100)])
        return base
    }

    func emptyClaudeCode() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("cc-\(UUID().uuidString)")
        made.append(u)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func testRootsAreFoundThroughTheDotClaudeFolder() throws {
        let base = try coworkTree()
        let roots = LocalReport.coworkRoots(base: base).map(\.lastPathComponent)
        XCTAssertEqual(roots.count, 2)
        XCTAssertTrue(roots.allSatisfy { $0 == "projects" })
        // The walker alone, started above .claude, would skip the dot folder and find nothing.
        XCTAssertNil(LocalReport.scan(root: base, coworkRoots: [], now: now, timeZone: .gmt, cycleStart: dec1))
    }

    func testRepeatedIdKeepsTheLargestRowOnce() throws {
        let base = try coworkTree()
        let r = try XCTUnwrap(LocalReport.scan(root: emptyClaudeCode(), coworkRoots: LocalReport.coworkRoots(base: base),
                                               now: now, timeZone: .gmt, cycleStart: dec1))
        // m1 counted once at 2,000 output tokens (not 10, not 4,000), plus m2 and m3.
        XCTAssertEqual(r.tokens?.values.reduce(0) { $0 + $1.output }, 2000 + 500 + 100)
        let rate = try XCTUnwrap(ModelRates.rate(for: "claude-opus-4-7", promptTokens: 1000))
        let one = { (o: Double) in rate.dollars(input: 1000, output: o, read: 0, write5m: 0, write1h: 0) }
        let total = one(2000) + one(500) + one(100)
        XCTAssertEqual(r.days.reduce(0) { $0 + $1.dollars }, total, accuracy: 1e-9)
        XCTAssertEqual(r.projects.map(\.name), ["Cowork"])
        XCTAssertEqual(r.sources?.map(\.name), ["Cowork"])
    }

    func testClaudeCodeAndCoworkSplit() throws {
        let cc = emptyClaudeCode()
        try write(cc, "-Users-x-Proj/a.jsonl", [line(id: "c1", output: 300, entry: "cli", cwd: "/Users/x/Proj")])
        let r = try XCTUnwrap(LocalReport.scan(root: cc, coworkRoots: LocalReport.coworkRoots(base: try coworkTree()),
                                               now: now, timeZone: .gmt, cycleStart: dec1))
        XCTAssertEqual(Set(r.sources?.map(\.name) ?? []), ["Claude Code", "Cowork"])
        XCTAssertEqual(Set(r.projects.map(\.name)), ["Proj", "Cowork"])
    }

    func testOtherLineIsCapUsedMinusLoggedNeverBelowZero() throws {
        XCTAssertEqual(LoggedCost.other(capUsed: 500, logged: 120), 380)
        XCTAssertEqual(LoggedCost.other(capUsed: 100, logged: 250), 0)
        let report = LocalReport(at: now, days: [.init(date: "2026-12-14", dollars: 250, models: [])], models: [], projects: [])
        let lc = try XCTUnwrap(LoggedCost.build(report: report, today: "2026-12-15", cycleStart: "2026-12-01", capUsed: 100))
        XCTAssertEqual(lc.other, 0)
        XCTAssertFalse(lc.localEmpty)
    }

    func testNothingLoggedShowsOnlyTheOtherLine() throws {
        let lc = try XCTUnwrap(LoggedCost.build(report: nil, today: "2026-12-15", cycleStart: "2026-12-01", capUsed: 340))
        XCTAssertTrue(lc.localEmpty)
        XCTAssertEqual(lc.other, 340)
        XCTAssertNil(LoggedCost.build(report: nil, today: "2026-12-15", cycleStart: "2026-12-01", capUsed: nil))
    }
}
