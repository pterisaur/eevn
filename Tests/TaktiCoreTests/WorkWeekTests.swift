import XCTest
@testable import TaktiCore
import PaceCore

/// "Week starts on" and "Regular days off": the defaults change nothing, and other weeks
/// flow through the workday count, the even share, days off and the chat line.
final class WorkWeekTests: XCTestCase {
    static let jan1 = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!

    func workdays(_ s: Settings, holidays: Set<String> = []) -> [String] {
        s.calendar(holidays: holidays).cycleWorkdays(resetsAt: Self.jan1)!
    }

    func settings(daysOff: [Int], weekStart: Int = 1) -> Settings {
        var s = Settings()
        s.noWorkDaysFile = ""
        s.regularDaysOff = daysOff
        s.weekStart = weekStart
        return s
    }

    // MARK: Defaults

    /// A new install and a settings file saved before these settings existed both read as a
    /// Sunday start with Saturday and Sunday off, and give December's 23 weekdays.
    func testDefaultsGiveTheSameResultsAsToday() throws {
        let fresh = Settings()
        XCTAssertEqual(fresh.weekStart, 1)
        XCTAssertEqual(fresh.regularDaysOff, [1, 7])
        let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"capFallbackDollars": 1250}"#.utf8))
        XCTAssertEqual(old.weekStart, 1)
        XCTAssertEqual(old.regularDaysOff, [1, 7])
        var s = Settings()
        s.noWorkDaysFile = ""
        let days = workdays(s)
        XCTAssertEqual(days, WorkCalendar(daysOff: []).cycleWorkdays(resetsAt: Self.jan1)!)
        XCTAssertEqual(days.count, 23)
        XCTAssertFalse(days.contains("2026-12-05"))
        XCTAssertFalse(days.contains("2026-12-06"))
    }

    /// The new keys round-trip through the settings file.
    func testSettingsRoundTrip() throws {
        let s = settings(daysOff: [5, 6], weekStart: 2)
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.regularDaysOff, [5, 6])
        XCTAssertEqual(back.weekStart, 2)
    }

    // MARK: Other weeks

    /// Sunday to Thursday: Friday and Saturday off. Sundays are workdays, Fridays are not.
    func testSundayToThursdayWeek() {
        let days = workdays(settings(daysOff: [6, 7]))
        XCTAssertEqual(days.count, 23)
        XCTAssertTrue(days.contains("2026-12-06"))
        XCTAssertFalse(days.contains("2026-12-04"))
        XCTAssertFalse(days.contains("2026-12-05"))
        XCTAssertEqual(days.first, "2026-12-01")
    }

    /// A Friday off: a six-day week. December has four Fridays, so 27 workdays, and the even
    /// share is the cap over 27.
    func testFridayOff() {
        let s = settings(daysOff: [6])
        let days = workdays(s)
        XCTAssertEqual(days.count, 27)
        XCTAssertFalse(days.contains("2026-12-11"))
        XCTAssertTrue(days.contains("2026-12-12"))
        XCTAssertTrue(days.contains("2026-12-13"))
        let p = Plan.compute(PlanInputs(cap: 1250, workdays: days, today: days[12], dayFraction: 0.5,
                                        spendBeforeToday: 0, spendNow: 0))
        XCTAssertEqual(p.share, 1250.0 / 27, accuracy: 0.001)
    }

    /// Holidays and added days off stack on top of the regular days off; a day off added on
    /// a regular day off changes nothing.
    func testDaysOffStackOnTop() {
        var s = settings(daysOff: [6])
        s.daysOff.add("2026-12-14")
        s.daysOff.add("2026-12-11")
        let days = workdays(s, holidays: ["2026-12-24"])
        XCTAssertEqual(days.count, 27 - 1 - 1)
        XCTAssertFalse(days.contains("2026-12-14"))
        XCTAssertFalse(days.contains("2026-12-24"))
        XCTAssertFalse(s.calendar().daysOff.contains("2026-12-11"), "a Friday is already off")
    }

    /// A week starting Monday orders the calendar columns Monday to Sunday.
    func testWeekStartingMonday() {
        XCTAssertEqual(Weekdays.ordered(from: 2), [2, 3, 4, 5, 6, 7, 1])
        XCTAssertEqual(Weekdays.ordered(from: 1), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(Weekdays.ordered(from: 7).first, 7)
        // December 1, 2026 is a Tuesday (3): one blank cell from Monday, two from Sunday.
        XCTAssertEqual(WorkCalendar.weekday("2026-12-01"), 3)
        XCTAssertEqual(Weekdays.lead(firstOfMonth: 3, weekStart: 2), 1)
        XCTAssertEqual(Weekdays.lead(firstOfMonth: 3, weekStart: 1), 2)
        XCTAssertEqual(Weekdays.lead(firstOfMonth: 3, weekStart: 3), 0)
        XCTAssertEqual(Weekdays.lead(firstOfMonth: 1, weekStart: 2), 6)
        // The week start never changes which days are workdays.
        XCTAssertEqual(workdays(settings(daysOff: [1, 7], weekStart: 2)), workdays(settings(daysOff: [1, 7])))
    }

    /// All seven days off would leave no workdays (and divide the cap by zero): it falls back
    /// to the weekend, and the command line refuses it.
    func testNeverAllSevenDaysOff() throws {
        XCTAssertEqual(WorkCalendar.validDaysOff(Set(1...7)), WorkCalendar.weekend)
        XCTAssertThrowsError(try Weekdays.parseList("sun,mon,tue,wed,thu,fri,sat"))
        XCTAssertEqual(try Weekdays.parseList("none"), [])
        XCTAssertEqual(try Weekdays.parseList("Fri, sat"), [6, 7])
        XCTAssertEqual(Weekdays.list([1, 7]), "Saturday and Sunday")
        XCTAssertEqual(Weekdays.list([6, 7]), "Friday and Saturday")
    }

    /// Through the engine: the status (and so the chat line and status line) counts the
    /// regular days off from the settings.
    func testEngineUsesTheRegularDaysOff() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = Engine(paths: Paths(root: dir))
        try engine.settingsStore.mutate(source: "test", change: "setup") { $0.noWorkDaysFile = ""; $0.regularDaysOff = [6] }
        let iso = ISO8601DateFormatter()
        engine.record(.success(Reading(takenAt: iso.date(from: "2026-12-17T06:59:00Z")!, usedDollars: 500, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: iso.date(from: "2026-12-17T19:28:00Z")!, usedDollars: 510, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: iso.date(from: "2026-12-17T19:30:00Z")!, write: false)
        XCTAssertEqual(s.plan?.workdaysTotal, 27)
        XCTAssertTrue(s.line.contains("Claude budget"))
    }
}
