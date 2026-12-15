import XCTest
@testable import TaktiCore
@testable import PaceCore

/// A day is measured whenever cap readings bracket it, at any time of day: the last reading
/// at or before its start and the first at or after its end. Spend between two readings is
/// split over the days it covers by their logged spend (by time when a day has no logs).
/// Denver is UTC-7 in December, so a day runs 07:00Z to 07:00Z.
final class MeasuredDaysTests: XCTestCase {
    let cal = WorkCalendar(daysOff: [])

    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    func h(_ t: String, _ used: Double) -> HistoryEntry { HistoryEntry(t: d(t), used: used, limit: 1250, source: "oauth") }
    func logs(_ days: [String: Double]) -> LocalReport {
        LocalReport(at: Date(), days: days.map { .init(date: $0.key, dollars: $0.value, models: []) }, models: [], projects: [])
    }
    func day(_ pts: [DayPoint], _ iso: String) -> DayPoint { pts.first { $0.date == iso }! }

    /// The Mac sleeps at 6 PM and wakes at 9 AM: every evening's spend lands in the next gap.
    func testSleepingEveningsStillMeasureTheDay() {
        let history = [h("2026-12-10T01:00:00Z", 300),   // Wed Dec 9, 6 PM
                       h("2026-12-10T16:00:00Z", 330),   // Thu Dec 10, 9 AM
                       h("2026-12-11T01:00:00Z", 380),   // Thu Dec 10, 6 PM
                       h("2026-12-11T16:00:00Z", 400),   // Fri Dec 11, 9 AM
                       h("2026-12-11T19:00:00Z", 420)]   // Fri Dec 11, noon
        let r = Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 420, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history, local: logs(["2026-12-09": 50, "2026-12-10": 60, "2026-12-11": 30]),
                                    calendar: cal, now: d("2026-12-11T19:05:00Z"))
        // Dec 10: its share of the overnight $30 by logs (60 x 9/24 against 50 x 6/24), all of
        // the daytime $50, and its share of the next overnight $20 (60 x 6/24 against 30 x 9/24).
        XCTAssertFalse(day(pts, "2026-12-10").estimated)
        let dec10: Double = 30.0 * 22.5 / 35.0 + 50.0 + 20.0 * 15.0 / 26.25   // $80.71
        XCTAssertEqual(day(pts, "2026-12-10").dollars, dec10, accuracy: 1e-9)
        // Dec 9 has no reading before it: estimated from its logs.
        XCTAssertTrue(day(pts, "2026-12-09").estimated)
        XCTAssertEqual(day(pts, "2026-12-09").dollars, 50)
        // Today: measured from the last reading before it began to the latest one.
        XCTAssertFalse(day(pts, "2026-12-11").estimated)
        let dec11: Double = 20.0 * 11.25 / 26.25 + 20.0
        XCTAssertEqual(day(pts, "2026-12-11").dollars, dec11, accuracy: 1e-9)
    }

    /// Off from Friday evening to Monday morning: the weekend is measured, split by logs.
    func testWeekendGapIsSplitByLogs() {
        let history = [h("2026-12-12T01:00:00Z", 500),   // Fri Dec 11, 6 PM
                       h("2026-12-14T16:00:00Z", 530)]   // Mon Dec 14, 9 AM
        let r = Reading(takenAt: d("2026-12-14T16:00:00Z"), usedDollars: 530, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history,
                                    local: logs(["2026-12-11": 40, "2026-12-12": 0, "2026-12-13": 5, "2026-12-14": 20]),
                                    calendar: cal, now: d("2026-12-14T19:00:00Z"))
        // Weights: Fri 40 x 6/24 = 10, Sat 0, Sun 5, Mon 20 x 9/24 = 7.5, of $30.
        XCTAssertFalse(day(pts, "2026-12-12").estimated)
        XCTAssertEqual(day(pts, "2026-12-12").dollars, 0, accuracy: 1e-9)
        XCTAssertEqual(day(pts, "2026-12-13").dollars, 30 * 5 / 22.5, accuracy: 1e-9)   // $6.67
        XCTAssertFalse(day(pts, "2026-12-14").estimated)
        XCTAssertEqual(day(pts, "2026-12-14").dollars, 10, accuracy: 1e-9)
        XCTAssertTrue(day(pts, "2026-12-11").estimated)
    }

    /// A reading from the previous cycle: the cap reset to $0 at the cycle start, so the first
    /// days are measured from the reset, never by subtracting across it.
    func testMonthRolloverMeasuresFromTheReset() {
        let history = [h("2026-11-30T20:00:00Z", 1200),  // Nov 30, previous cycle
                       h("2026-12-02T19:00:00Z", 80)]    // Wed Dec 2, noon
        let r = Reading(takenAt: d("2026-12-02T19:00:00Z"), usedDollars: 80, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history, local: logs(["2026-12-01": 30, "2026-12-02": 10]),
                                    calendar: cal, now: d("2026-12-02T19:05:00Z"))
        // The cycle starts Dec 1 00:00 UTC (Nov 30, 5 PM Denver); Dec 1 takes that evening too
        // (31 h, all of its logs), Dec 2 12 of 24 h (half its logs): $80 x 30/35 and $80 x 5/35.
        XCTAssertFalse(day(pts, "2026-12-01").estimated)
        XCTAssertEqual(day(pts, "2026-12-01").dollars, 80 * 30 / 35, accuracy: 1e-9)   // $68.57
        XCTAssertFalse(day(pts, "2026-12-02").estimated)
        XCTAssertEqual(day(pts, "2026-12-02").dollars, 80 * 5 / 35, accuracy: 1e-9)
        XCTAssertTrue(pts.allSatisfy { $0.dollars >= 0 })
    }

    /// Takti first ran on Dec 3: the days before its first reading are estimated.
    func testDaysBeforeTheFirstReadingAreEstimated() {
        let history = [h("2026-12-03T16:00:00Z", 150), h("2026-12-03T19:00:00Z", 160)]
        let r = Reading(takenAt: d("2026-12-03T19:00:00Z"), usedDollars: 160, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history, local: logs(["2026-12-01": 70, "2026-12-02": 60]),
                                    calendar: cal, now: d("2026-12-03T19:05:00Z"))
        XCTAssertTrue(day(pts, "2026-12-01").estimated)
        XCTAssertEqual(day(pts, "2026-12-01").dollars, 70)
        XCTAssertTrue(day(pts, "2026-12-02").estimated)
        // Today began before the first reading, so it is estimated too (no logs: no reading).
        XCTAssertTrue(day(pts, "2026-12-03").estimated)
        XCTAssertTrue(day(pts, "2026-12-03").noReading == false)
    }
}
