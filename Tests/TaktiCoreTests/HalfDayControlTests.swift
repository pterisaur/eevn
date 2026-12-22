import XCTest
@testable import TaktiCore
@testable import PaceCore

/// Half days end to end: `eevn days-off add DATE --half`, the list, undo, calendar
/// events titled "half day", and the status a half day produces.
final class HalfDayControlTests: XCTestCase {
    var dir: URL!
    var engine: Engine!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-half-\(UUID().uuidString)")
        engine = Engine(paths: Paths(root: dir))
        try? engine.settingsStore.mutate(source: "test", change: "no imports") { $0.noWorkDaysFile = "" }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func seed(before: Double, spent: Double) {
        engine.record(.success(Reading(takenAt: d("2026-12-17T06:59:00Z"), usedDollars: before, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-17T19:28:00Z"), usedDollars: before + spent, limitDollars: 1250, source: "oauth")))
    }

    func testAddHalfListAndUndoRoundTrip() throws {
        let store = engine.settingsStore
        let p = try DaysOffControl.add("2026-12-24", label: nil, worked: false, half: true, to: store.load())
        XCTAssertEqual(p.description, "half day added: 2026-12-24 (off after 12:30 PM)")
        XCTAssertEqual(p.settings.daysOff.half, ["2026-12-24"])
        XCTAssertFalse(p.settings.daysOff.added.contains("2026-12-24"))
        try store.mutate(source: "cli", change: p.description) { $0 = p.settings }

        // Saved and read back from the days-off part of settings.json.
        XCTAssertEqual(store.load().daysOff.half, ["2026-12-24"])
        let list = DaysOffControl.list(engine: engine, settings: store.load(), from: "2026-12-01", through: "2026-12-31")
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].date, "2026-12-24")
        XCTAssertTrue(list[0].half)
        XCTAssertEqual(list[0].label, "Half day")
        XCTAssertEqual(list[0].source, "added in Eevn")
        XCTAssertEqual(engine.calendar().weight("2026-12-24"), 0.5)

        try store.undo(source: "test")
        XCTAssertEqual(store.load().daysOff.half, [])
        XCTAssertEqual(engine.calendar().weight("2026-12-24"), 1)
        XCTAssertTrue(DaysOffControl.list(engine: engine, settings: store.load(), from: "2026-12-01", through: "2026-12-31").isEmpty)
    }

    func testHalfRangeLabelAndRefusals() throws {
        let p = try DaysOffControl.add("2026-12-23..2026-12-24", label: "Dentist", worked: false, half: true, to: Settings())
        XCTAssertEqual(p.settings.daysOff.half, ["2026-12-23", "2026-12-24"])
        XCTAssertEqual(p.settings.dayOffLabels["2026-12-23"], "Dentist")
        XCTAssertEqual(p.description, "half days added: 2026-12-23 to 2026-12-24 (off after 12:30 PM) (Dentist)")
        XCTAssertThrowsError(try DaysOffControl.add("2026-12-24", label: nil, worked: true, half: true, to: Settings()))
        // A full day off afterwards replaces the half day.
        let full = try DaysOffControl.add("2026-12-24", label: nil, worked: false, to: p.settings)
        XCTAssertEqual(full.settings.daysOff.half, ["2026-12-23"])
        // Removing makes it a full workday.
        let removed = try DaysOffControl.remove("2026-12-23", from: p.settings)
        XCTAssertFalse(removed.settings.daysOff.half.contains("2026-12-23"))
    }

    func testCalendarEventTitledHalfDayIsAHalfDay() throws {
        engine.saveCalendarDaysCache(CalendarDaysCache(days: [
            "2026-12-24": ["Half day (Work)"], "2026-12-23": ["half-day, then PTO (Work)", "PTO (Work)"],
        ], at: Date()))
        XCTAssertEqual(engine.calendarHalfDays(), ["2026-12-24"])
        XCTAssertFalse(Engine.saysHalfDay("PTO (Half Day Club)"))
        XCTAssertTrue(Engine.saysHalfDay("Half-day Friday (Work)"))
        let cal = engine.calendar()
        XCTAssertEqual(cal.weight("2026-12-24"), 0.5)
        XCTAssertEqual(cal.weight("2026-12-23"), 0)   // a full day-off event wins
        let list = DaysOffControl.list(engine: engine, settings: engine.settingsStore.load(), from: "2026-12-24", through: "2026-12-24")
        XCTAssertTrue(list[0].half)
        // "Work this day anyway" makes it a full workday.
        try engine.settingsStore.mutate(source: "test", change: "worked") { $0.daysOff.workAnyway("2026-12-24") }
        XCTAssertEqual(engine.calendar().weight("2026-12-24"), 1)
    }

    /// Workday 13, Thu Dec 17 at 12:30 PM Denver, made a half day: its work is done at 12:30.
    func testStatusOnAHalfDayAndRepaceUndo() throws {
        seed(before: 450, spent: 10)
        let now = d("2026-12-17T19:30:00Z")
        try engine.settingsStore.mutate(source: "cli", change: "half day: 2026-12-17") { $0.daysOff.addHalf("2026-12-17") }
        let s0 = engine.status(now: now, write: false)
        let p = s0.plan!
        // $1,250 / 22.5 = $55.56 a workday; today's half is $27.78, plus $216.67 carried
        // over (12 x $55.56 planned, $450 spent).
        XCTAssertEqual(p.share, 55.5556, accuracy: 1e-4)
        XCTAssertEqual(p.todayShare!, 27.7778, accuracy: 1e-4)
        XCTAssertEqual(p.carryover, 216.6667, accuracy: 1e-4)
        XCTAssertEqual(p.dayFraction, 1)
        XCTAssertEqual(Rounded.today(p)!.allowance, 245)
        XCTAssertEqual(s0.display.headline, "$235 left today")
        // A half day keeps only "half day, ends …" after the count, so the caption fits 308 pt.
        XCTAssertEqual(s0.display.caption, "Workday 13 of 22.5 \u{2022} half day, ends 12:30 PM")
        XCTAssertEqual(s0.display.workdaysLeft, "10")

        // Re-pace: $800 over the half day and 10 workdays after it (10.5) = $76.19.
        try engine.repace(source: "app", now: now)
        XCTAssertEqual(engine.settingsStore.changes().last!.change, "re-paced 2026-12-17: +$20 a day ($56 to $76)")
        let s1 = engine.status(now: now, write: false)
        XCTAssertEqual(s1.plan!.share, 76.1905, accuracy: 1e-4)
        XCTAssertEqual(s1.plan!.todayShare!, 38.0952, accuracy: 1e-4)
        XCTAssertEqual(s1.display.headline, "$28 left today")
        try engine.undoRepace(source: "app")
        XCTAssertEqual(engine.status(now: now, write: false).display.headline, "$235 left today")
    }
}
