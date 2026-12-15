import XCTest
@testable import TaktiCore

/// TokenTracker's cache is read from a fixture file only; the real file is never touched.
final class TokenTrackerCacheTests: XCTestCase {
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("tokentracker-status-2026-12-17.json")
    let now = ISO8601DateFormatter().date(from: "2026-12-17T19:30:00Z")!

    func temp(_ json: String) throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("tt-\(UUID().uuidString).json")
        try json.write(to: u, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    func testPercentOfCapBecomesDollars() throws {
        let r = try TokenTrackerCache.read(url: fixture, capDollars: 1250, now: now)
        XCTAssertEqual(r.usedDollars, 525, accuracy: 0.001)
        XCTAssertEqual(r.limitDollars, 1250)
        XCTAssertEqual(r.source, "tokentracker")
        XCTAssertEqual(Reading.sourceLabel(r.source), "TokenTracker cache")
    }

    func testUsesTheClaudeEntrysOwnUpdateTimeAndReset() throws {
        let r = try TokenTrackerCache.read(url: fixture, capDollars: 1250, now: now)
        XCTAssertEqual(r.takenAt, ISO8601DateFormatter().date(from: "2026-12-17T18:45:00Z"))
        XCTAssertEqual(r.resetsAt, ISO8601DateFormatter().date(from: "2027-01-01T07:00:00Z"))
    }

    func testOlderThan36HoursIsRejected() throws {
        let fresh = ISO8601DateFormatter().date(from: "2026-12-19T06:44:00Z")!
        XCTAssertNoThrow(try TokenTrackerCache.read(url: fixture, capDollars: 1250, now: fresh))
        let stale = ISO8601DateFormatter().date(from: "2026-12-19T06:46:00Z")!
        XCTAssertThrowsError(try TokenTrackerCache.read(url: fixture, capDollars: 1250, now: stale)) {
            XCTAssertTrue(String(describing: $0).contains("36 hours"))
        }
    }

    func testNotAMonthlyCapSnapshotIsRejected() throws {
        let provider = try temp(#"{"updatedAt":"2026-12-17T19:00:00Z","tools":{"claude":{"source":"provider","monthlyCap":true,"sessionUsedPercent":30}}}"#)
        XCTAssertThrowsError(try TokenTrackerCache.read(url: provider, capDollars: 1250, now: now))
        let weekly = try temp(#"{"updatedAt":"2026-12-17T19:00:00Z","tools":{"claude":{"source":"snapshot","sessionUsedPercent":30}}}"#)
        XCTAssertThrowsError(try TokenTrackerCache.read(url: weekly, capDollars: 1250, now: now))
    }

    func testFallsBackToTheFileUpdateTime() throws {
        let u = try temp(#"{"updatedAt":"2026-12-17T19:00:00Z","tools":{"claude":{"source":"snapshot","monthlyCap":true,"sessionUsedPercent":10}}}"#)
        let r = try TokenTrackerCache.read(url: u, capDollars: 1000, now: now)
        XCTAssertEqual(r.usedDollars, 100, accuracy: 0.001)
        XCTAssertEqual(r.takenAt, ISO8601DateFormatter().date(from: "2026-12-17T19:00:00Z"))
    }

    func testMissingFileSaysSo() {
        let u = URL(fileURLWithPath: "/nonexistent/tokentracker/status.json")
        XCTAssertThrowsError(try TokenTrackerCache.read(url: u, capDollars: 1250, now: now)) {
            XCTAssertEqual(String(describing: $0), "No TokenTracker cache file.")
        }
    }
}
