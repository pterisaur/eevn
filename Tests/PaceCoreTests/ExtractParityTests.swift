import XCTest
@testable import PaceCore

/// The monthly pace cases from scripts/tokentracker/extract.test.mjs, ported so
/// the Swift engine and the JS one agree to a tenth of a percent.
final class ExtractParityTests: XCTestCase {
    // December 2026 with an example calendar: off Dec 21-25 and 28-31,
    // which leaves 14 work days (Dec 1-4, 7-11, 14-18).
    let dec2026Off: Set<String> = [
        "2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24", "2026-12-25",
        "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31",
    ]
    let jan1 = iso("2027-01-01T00:00:00Z")

    func pct(_ at: String, _ off: Set<String>) -> Double {
        WorkCalendar(daysOff: off).expectedPercent(resetsAt: jan1, at: iso(at))
    }

    func testCountsWorkDays_429pmDec2Is1_94Of14() {
        let got = pct("2026-12-02T23:29:00Z", dec2026Off)
        XCTAssertEqual(got, ((1 + 8.4833 / 9) / 14 * 1000).rounded() / 10)
        XCTAssertEqual(got, 13.9)
    }

    func testAddsNothingOnAWeekend() {
        let friday = pct("2026-12-05T01:00:00Z", dec2026Off)
        let sunday = pct("2026-12-06T19:00:00Z", dec2026Off)
        XCTAssertEqual(friday, 28.6)
        XCTAssertEqual(sunday, friday)
    }

    func testDayStartsAt8amAndIsFullAt5pmDenver() {
        XCTAssertEqual(pct("2026-12-03T13:00:00Z", dec2026Off), 14.3)
        XCTAssertEqual(pct("2026-12-03T00:30:00Z", dec2026Off), 14.3)
    }

    func testFullOnceTheLastWorkDayEnds() {
        XCTAssertEqual(pct("2026-12-22T18:00:00Z", dec2026Off), 100)
    }

    func testNoDaysOffUsesEveryWeekday() {
        let got = pct("2026-12-02T23:29:00Z", [])
        XCTAssertEqual(got, ((1 + 8.4833 / 9) / 23 * 1000).rounded() / 10)
    }

    func testCycleNotStartingOnThe1stFallsBackToLinear() {
        let resets = iso("2027-01-15T00:00:00Z")
        let at = iso("2026-12-30T12:00:00Z")
        let got = WorkCalendar().expectedPercent(resetsAt: resets, at: at)
        XCTAssertEqual(got, 50.0)
    }

    func testDaysOffFileImport() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("no-work-days.json")
        try #"{"source":"x","days":["2026-12-24","2026-12-25","bad"]}"#.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(DaysOff.importFile(file), ["2026-12-24", "2026-12-25"])
        var d = DaysOff()
        d.add("2026-12-18")
        d.workAnyway("2026-12-24")
        XCTAssertEqual(d.effective(imported: DaysOff.importFile(file)), ["2026-12-18", "2026-12-25"])
    }
}

func iso(_ s: String) -> Date {
    ISO8601DateFormatter().date(from: s)!
}
