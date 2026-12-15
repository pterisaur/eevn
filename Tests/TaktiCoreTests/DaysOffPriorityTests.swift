import XCTest
@testable import TaktiCore
@testable import PaceCore

/// One winner per date (public holiday, calendar keyword match, file, then added in
/// Takti; "work this day anyway" overrides all), removing what was added by hand,
/// weekends never counted, and auto re-pace re-pacing once when it is turned on.
final class DaysOffPriorityTests: XCTestCase {
    var dir: URL!
    var engine: Engine!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("takti-prio-\(UUID().uuidString)")
        engine = Engine(paths: Paths(root: dir))
        try? engine.settingsStore.mutate(source: "test", change: "no imports") { $0.noWorkDaysFile = "" }
        var hol = CalendarFeed(id: "hol", name: "Company Holidays", role: .holidays)
        hol.days = ["2026-12-25": ["Christmas"], "2026-12-26": ["Boxing Day"]]   // Dec 26 is a Saturday
        var ooo = CalendarFeed(id: "ooo", name: "Team OOO", role: .daysOff)
        // A multi-day event, Fri Dec 18 to Mon Dec 21, over a weekend; and PTO on Christmas.
        ooo.days = ["2026-12-18": ["PTO"], "2026-12-19": ["PTO"], "2026-12-20": ["PTO"], "2026-12-21": ["PTO"],
                    "2026-12-25": ["PTO"]]
        try? JSON.write([hol, ooo], to: Paths(root: dir).feeds)
        try? engine.settingsStore.mutate(source: "test", change: "holidays") { $0.holidayCalendarID = "feed:hol" }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    var s: Settings { engine.settingsStore.load() }
    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    func winner(_ iso: String) -> DayWinner? { engine.dayWinner(iso, settings: s) }

    // MARK: Priority

    func testHolidayThenCalendarThenAddedNoToggling() throws {
        try engine.settingsStore.mutate(source: "test", change: "added") {
            $0.daysOff.add("2026-12-25"); $0.dayOffLabels["2026-12-25"] = "My day"
            $0.daysOff.add("2026-12-21")
            $0.daysOff.add("2026-12-22"); $0.dayOffLabels["2026-12-22"] = "Errands"
        }
        // Christmas: holiday beats the calendar PTO and the added day.
        XCTAssertEqual(winner("2026-12-25")?.kind, .holiday)
        XCTAssertEqual(winner("2026-12-25")?.label, "Christmas")
        XCTAssertEqual(winner("2026-12-25")?.shadowedAdded, true)
        // Dec 21: the calendar keyword match beats the added day.
        XCTAssertEqual(winner("2026-12-21")?.kind, .calendar)
        XCTAssertEqual(winner("2026-12-21")?.label, "PTO (Team OOO)")
        // Dec 22: only added in Takti.
        XCTAssertEqual(winner("2026-12-22")?.kind, .added)
        XCTAssertEqual(winner("2026-12-22")?.label, "Errands")
        XCTAssertNil(winner("2026-12-23"))

        let list = DaysOffControl.list(engine: engine, settings: s, from: "2026-12-18", through: "2026-12-31")
        XCTAssertEqual(list.map(\.date), ["2026-12-18", "2026-12-21", "2026-12-22", "2026-12-25"])
        XCTAssertEqual(list.map(\.source), ["calendar", "calendar", "added in Takti", "public holidays (Company Holidays)"])
        XCTAssertEqual(list[3].label, "Christmas")

        // Work this day anyway overrides the holiday with one action.
        try engine.settingsStore.mutate(source: "test", change: "worked") { $0.daysOff.workAnyway("2026-12-25") }
        XCTAssertEqual(winner("2026-12-25")?.worked, true)
        XCTAssertFalse(engine.calendar().daysOff.contains("2026-12-25"))
        XCTAssertEqual(engine.calendar().weight("2026-12-25"), 1)
    }

    func testCalendarBeatsAddedHalfDayAndHolidayBeatsCalendarHalfDay() throws {
        engine.saveCalendarDaysCache(CalendarDaysCache(days: ["2026-12-24": ["Half day (Work)"], "2026-12-25": ["Half day (Work)"]], at: Date()))
        try engine.settingsStore.mutate(source: "test", change: "added") { $0.daysOff.add("2026-12-24") }
        XCTAssertEqual(winner("2026-12-24")?.kind, .calendarHalf)
        XCTAssertEqual(engine.calendar().weight("2026-12-24"), 0.5)
        XCTAssertEqual(winner("2026-12-25")?.kind, .holiday)
        XCTAssertEqual(engine.calendar().weight("2026-12-25"), 0)
    }

    // MARK: Removing what was added

    func testRemovingAnAddedDateDeletesItAndUndoBringsItBack() throws {
        let store = engine.settingsStore
        let p = try DaysOffControl.add("2026-12-22..2026-12-23", label: "Trip", worked: false, to: s)
        try store.mutate(source: "cli", change: p.description) { $0 = p.settings }
        XCTAssertEqual(engine.calendar().weight("2026-12-22"), 0)
        let r = try DaysOffControl.remove("2026-12-22", from: s)
        try store.mutate(source: "cli", change: r.description) { $0 = r.settings }
        XCTAssertEqual(s.daysOff.added, ["2026-12-23"])
        XCTAssertEqual(s.daysOff.removed, [])
        XCTAssertNil(s.dayOffLabels["2026-12-22"])
        XCTAssertNil(winner("2026-12-22"))
        XCTAssertEqual(engine.calendar().weight("2026-12-22"), 1)
        try store.undo(source: "test")
        XCTAssertEqual(s.daysOff.added, ["2026-12-22", "2026-12-23"])
    }

    func testRemovingAnAddedDateUnderAHolidayLeavesTheHoliday() throws {
        try engine.settingsStore.mutate(source: "test", change: "added") { $0.daysOff.add("2026-12-25") }
        let r = try DaysOffControl.remove("2026-12-25", from: s)
        XCTAssertEqual(r.settings.daysOff.added, [])
        XCTAssertEqual(r.settings.daysOff.removed, [])
        try engine.settingsStore.mutate(source: "cli", change: r.description) { $0 = r.settings }
        XCTAssertEqual(winner("2026-12-25")?.kind, .holiday)
        XCTAssertEqual(winner("2026-12-25")?.shadowedAdded, false)
    }

    // MARK: Weekends

    func testWeekendsAreNeverDaysOff() throws {
        // The Friday-to-Monday event counts Fri and Mon only; the Saturday holiday not at all.
        XCTAssertEqual(Set(engine.calendarDaysOff().keys), ["2026-12-18", "2026-12-21", "2026-12-25"])
        XCTAssertNil(engine.holidayDays()["2026-12-26"])
        XCTAssertNil(winner("2026-12-19"))
        XCTAssertNil(winner("2026-12-26"))
        let cal = engine.calendar()
        XCTAssertTrue(cal.daysOff.isDisjoint(with: ["2026-12-19", "2026-12-20", "2026-12-26", "2026-12-27"]))
        XCTAssertEqual(cal.daysOff, ["2026-12-18", "2026-12-21", "2026-12-25"])
        // A manual range over a weekend adds only its weekdays.
        let p = try DaysOffControl.add("2026-12-31..2027-01-04", label: nil, worked: false, to: s)
        XCTAssertEqual(p.dates, ["2026-12-31", "2027-01-01", "2027-01-04"])
        XCTAssertEqual(p.weekends, ["2027-01-02", "2027-01-03"])
        // Even a weekend written into the file by hand is dropped.
        var d = DaysOff(added: ["2027-01-02", "2027-01-04"])
        d.addHalf("2027-01-03")
        XCTAssertEqual(d.resolve(file: ["2027-01-09"]).off, ["2027-01-04"])
        XCTAssertEqual(d.resolve().half, [])
    }

    // MARK: Auto re-pace turned on

    func seed(before: Double, spent: Double) {
        engine.record(.success(Reading(takenAt: d("2026-12-17T06:59:00Z"), usedDollars: before, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-17T19:28:00Z"), usedDollars: before + spent, limitDollars: 1250, source: "oauth")))
    }

    func testTurningAutoRepaceOnRepacesOnceAtOnce() throws {
        try engine.settingsStore.mutate(source: "test", change: "plain") { $0.holidayCalendarID = "none" }
        try? FileManager.default.removeItem(at: Paths(root: dir).feeds)
        seed(before: 450, spent: 10)
        let noon = d("2026-12-17T19:30:00Z")   // 12:30 PM Denver, half the workday
        let what = try engine.setAutoRepace(true, source: "app", now: noon)
        // $800 left over Dec 17 and the 10 workdays after it: $72.73 a day (was $54).
        XCTAssertEqual(what, "auto re-pace turned on; re-paced 2026-12-17: $73 a day (was $54)")
        XCTAssertTrue(s.autoRepace)
        XCTAssertEqual(s.baseline?.date, "2026-12-17")
        XCTAssertEqual(s.baseline?.spentAtRepace, 10)

        let p = engine.status(now: noon, write: false).plan!
        XCTAssertEqual(p.mode, .autoTurnedOn)
        XCTAssertEqual(p.allowance!, 800.0 / 11, accuracy: 1e-9)
        // The mark starts at the spend when it was turned on, not at half of the allowance.
        XCTAssertEqual(p.paceMarkDollars!, 10, accuracy: 1e-9)
        XCTAssertEqual(p.state, .onPace)
        XCTAssertEqual(engine.status(now: noon, write: false).display.caption,
                       "Workday 13 of 23 \u{2022} auto re-paced when turned on")

        // Later the same day: the mark runs on to the allowance at 5 PM.
        let three = d("2026-12-17T22:15:00Z")   // 3:15 PM Denver: 80.6% of the workday
        let f = (15.25 - 8) / 9
        let later = engine.status(now: three, write: false).plan!
        XCTAssertEqual(later.paceMarkDollars!, 10 + (800.0 / 11 - 10) * (f - 0.5) / 0.5, accuracy: 1e-6)

        // Went over: the went-over rule still applies.
        engine.record(.success(Reading(takenAt: d("2026-12-17T22:16:00Z"), usedDollars: 450 + 90, limitDollars: 1250, source: "oauth")))
        let over = engine.status(now: d("2026-12-17T22:17:00Z"), write: false).plan!
        XCTAssertEqual(over.mode, .autoWentOver)
        XCTAssertEqual(over.futureShare, 710.0 / 10, accuracy: 1e-9)

        // One undo turns it off and drops the re-pace.
        try engine.settingsStore.undo(source: "test")
        XCTAssertFalse(s.autoRepace)
        XCTAssertNil(s.baseline)
    }

    func testAutoRepaceNextDayUsesTheFivePMRule() throws {
        try engine.settingsStore.mutate(source: "test", change: "plain") { $0.holidayCalendarID = "none" }
        try? FileManager.default.removeItem(at: Paths(root: dir).feeds)
        seed(before: 450, spent: 10)
        try engine.setAutoRepace(true, source: "app", now: d("2026-12-17T19:30:00Z"))
        engine.record(.success(Reading(takenAt: d("2026-12-18T06:59:00Z"), usedDollars: 500, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-18T17:00:00Z"), usedDollars: 505, limitDollars: 1250, source: "oauth")))
        let p = engine.status(now: d("2026-12-18T17:01:00Z"), write: false).plan!
        XCTAssertEqual(p.mode, .autoEndOfDay)
        XCTAssertEqual(p.allowance!, 750.0 / 10, accuracy: 1e-9)
        // Turning it on again does nothing.
        XCTAssertEqual(try engine.setAutoRepace(true, source: "app"), "auto re-pace is already on")
        // Off: the plan goes back to before it was turned on (even, no re-pace to undo).
        XCTAssertEqual(try engine.setAutoRepace(false, source: "app"), "auto re-pace turned off; plan back to before it was turned on")
        XCTAssertNil(s.baseline)
        let st = engine.status(now: d("2026-12-18T17:01:00Z"), write: false)
        XCTAssertEqual(st.plan?.mode, .even)
        XCTAssertEqual(st.display.captionUndo, false)
    }

    func testTurningAutoRepaceOffTheSameDayKeepsAnEarlierManualRepace() throws {
        try engine.settingsStore.mutate(source: "test", change: "plain") { $0.holidayCalendarID = "none" }
        try? FileManager.default.removeItem(at: Paths(root: dir).feeds)
        seed(before: 450, spent: 10)
        let noon = d("2026-12-17T19:30:00Z")
        try engine.repace(source: "app", now: noon)
        let manual = s.baseline
        try engine.setAutoRepace(true, source: "app", now: d("2026-12-17T20:30:00Z"))
        XCTAssertNotEqual(s.baseline, manual)
        try engine.setAutoRepace(false, source: "app", now: noon)
        XCTAssertEqual(s.baseline, manual)
        let st = engine.status(now: noon, write: false)
        XCTAssertEqual(st.plan?.mode, .repaced)
        XCTAssertTrue(st.display.caption.hasSuffix("re-paced Dec 17"))
        // That manual re-pace can still be undone.
        try engine.undoRepace(source: "app")
        XCTAssertNil(s.baseline)
    }
}
