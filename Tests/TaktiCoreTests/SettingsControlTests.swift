import XCTest
@testable import TaktiCore
@testable import PaceCore

/// `eevn settings` and `eevn days-off`: every key reads and writes, changes are
/// logged and undoable, and days-off ranges, labels, worked days and dry runs behave.
final class SettingsControlTests: XCTestCase {
    var home: URL!
    var store: SettingsStore!

    let ctx = SettingsContext(
        calendars: [
            CalendarInfo(id: "cal-work", title: "Work", account: "Exchange"),
            CalendarInfo(id: "cal-team", title: "Team", account: "Google"),
            CalendarInfo(id: "cal-hol", title: "Holidays", account: "Subscribed", isHolidays: true),
            CalendarInfo(id: "cal-dup1", title: "Shared", account: "A"),
            CalendarInfo(id: "cal-dup2", title: "Shared", account: "B"),
        ],
        feeds: {
            var h = CalendarFeed(id: "feed-co", name: "Company Holidays", role: .holidays)
            h.days = ["2026-12-25": ["Christmas"]]
            return [h, CalendarFeed(id: "feed-ooo", name: "Team OOO", role: .daysOff)]
        }())

    override func setUp() {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-settings-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        store = SettingsStore(paths: Paths(root: home))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    func set(_ k: String, _ v: String) throws -> String {
        try SettingsControl.set(k, v, store: store, source: "test", ctx)
    }

    func get(_ k: String) -> String { SettingsControl.key(k)!.get(store.load(), ctx) }

    // MARK: Every key

    /// Each key with a value to set and what `get` shows afterwards.
    let cases: [(key: String, value: String, shows: String)] = [
        ("work-start", "8:30am", "8:30 AM"),
        ("work-end", "6pm", "6:00 PM"),
        ("time-zone", "America/New_York", "America/New_York"),
        ("auto-repace", "on", "on"),
        ("first-alert", "70%", "70%"),
        ("second-alert", "120", "120%"),
        ("ahead-alert", "off", "off"),
        ("ahead-by", "2.5", "2.5 workdays"),
        ("low-allowance-alert", "off", "off"),
        ("cap-fallback", "$2,000", "$2,000"),
        ("open-at-login", "on", "on (macOS: not reported yet; open the app to apply it)"),
        ("days-off-calendars", "Work, cal-team", "Work, Team"),
        ("day-off-keywords", "PTO, OOO, pto, Leave", "PTO, OOO, Leave"),
        ("public-holidays", "company holidays", "Company Holidays (calendar by URL)"),
        ("no-work-days-file", "none", "none"),
        ("palette", "green-sand-red", "green-sand-red"),
        ("menu-bar-shape", "gauge", "gauge"),
        ("menu-bar-color", "mono", "mono"),
        ("week-start", "mon", "Monday"),
        ("regular-days-off", "fri,sat", "Friday and Saturday"),
    ]

    func testCapFallbackDefaultsToOneThousand() throws {
        XCTAssertEqual(Settings().capFallbackDollars, 1000)
        let decoded = try JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.capFallbackDollars, 1000)
    }

    func testEveryKeyIsCovered() {
        XCTAssertEqual(Set(cases.map(\.key)), Set(SettingsControl.keys.map(\.name)))
    }

    func testEveryKeySetsAndReadsBack() throws {
        for c in cases {
            _ = try set(c.key, c.value)
            XCTAssertEqual(get(c.key), c.shows, c.key)
        }
        XCTAssertEqual(store.changes().count, cases.count, "one logged change per set")
        XCTAssertTrue(store.changes().allSatisfy { $0.source == "test" && $0.before != nil })
    }

    func testEveryKeyRoundTripsThroughUndo() throws {
        for c in cases {
            let before = store.load()
            _ = try set(c.key, c.value)
            XCTAssertNotEqual(store.load(), before, "\(c.key) changed something")
            try store.undo(source: "test")
            XCTAssertEqual(store.load(), before, "undo restores \(c.key)")
        }
    }

    func testDefaultsAndSpecialValues() throws {
        XCTAssertEqual(get("time-zone"), "America/Denver")
        XCTAssertEqual(get("open-at-login"), "not set here (the app's own setting stands) (macOS: not reported yet; open the app to apply it)")
        XCTAssertTrue(get("days-off-calendars").hasPrefix("default"))
        XCTAssertTrue(get("public-holidays").hasPrefix("default"))
        _ = try set("public-holidays", "none")
        XCTAssertEqual(store.load().holidayCalendarID, "none")
        _ = try set("public-holidays", "Holidays")
        XCTAssertEqual(store.load().holidayCalendarID, "cal-hol")
        _ = try set("days-off-calendars", "none")
        XCTAssertEqual(store.load().daysOffCalendarIDs, [])
        _ = try set("days-off-calendars", "default")
        XCTAssertNil(store.load().daysOffCalendarIDs)
        _ = try set("ahead-alert", "off")
        _ = try set("ahead-alert", "on")
        XCTAssertEqual(store.load().driftAlertWorkdays, 1.0)
        _ = try set("time-zone", "default")
        XCTAssertNil(store.load().timeZoneID)
    }

    func testTimeZoneMovesTheWorkCalendar() throws {
        _ = try set("time-zone", "Europe/Helsinki")
        XCTAssertEqual(store.load().calendar().timeZone.identifier, "Europe/Helsinki")
    }

    func testBadValuesAreRefusedAndNothingIsLogged() {
        let bad: [(String, String)] = [
            ("work-start", "25"), ("work-start", "6pm"), ("time-zone", "Mars/Base"), ("auto-repace", "maybe"),
            ("first-alert", "5"), ("ahead-by", "9"), ("cap-fallback", "50"), ("days-off-calendars", "Nope"),
            ("days-off-calendars", "Shared"), ("public-holidays", "Team OOO"), ("day-off-keywords", " , "),
            ("no-work-days-file", "/no/such/file.json"), ("no-such-key", "1"),
        ]
        for (k, v) in bad {
            XCTAssertThrowsError(try set(k, v), "\(k)=\(v)")
        }
        XCTAssertTrue(store.changes().isEmpty)
    }

    func testCalendarNamesNeedTheAppsList() {
        XCTAssertThrowsError(try SettingsControl.set("days-off-calendars", "Work", store: store, source: "test", SettingsContext())) {
            XCTAssertTrue("\($0)".contains("hasn't listed your Mac calendars"))
        }
    }

    func testDryRunWritesNothing() throws {
        let (next, desc) = try SettingsControl.applying("auto-repace", "on", to: store.load(), ctx)
        XCTAssertTrue(next.autoRepace)
        XCTAssertEqual(desc, "auto re-pace turned on")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.paths.settings.path))
        XCTAssertTrue(store.changes().isEmpty)
    }

    func testNewSettingsSurviveSaveAndLoad() throws {
        var s = Settings()
        s.timeZoneID = "Asia/Tokyo"
        s.openAtLogin = false
        s.dayOffLabels = ["2026-12-21": "Winter break"]
        try JSON.write(s, to: store.paths.settings)
        XCTAssertEqual(store.load(), s)
        try JSON.write(Settings(), to: store.paths.settings)
        XCTAssertNil(store.load().openAtLogin, "absent stays nil")
    }

    // MARK: Days off

    func testRangesSkipWeekends() throws {
        XCTAssertEqual(try DaysOffControl.dates("2026-12-24..2026-12-28"),
                       ["2026-12-24", "2026-12-25", "2026-12-26", "2026-12-27", "2026-12-28"])
        let p = try DaysOffControl.add("2026-12-24..2026-12-28", label: "Winter break", worked: false, to: Settings())
        XCTAssertEqual(p.dates, ["2026-12-24", "2026-12-25", "2026-12-28"])
        XCTAssertEqual(p.weekends, ["2026-12-26", "2026-12-27"])
        XCTAssertEqual(p.settings.daysOff.added, ["2026-12-24", "2026-12-25", "2026-12-28"])
        XCTAssertEqual(p.settings.dayOffLabels["2026-12-28"], "Winter break")
        XCTAssertEqual(p.description, "days off added: 2026-12-24 to 2026-12-28 (Winter break)")
    }

    func testBadRangesAreRefused() {
        XCTAssertThrowsError(try DaysOffControl.dates("2026-12-24..2026-12-20"))
        XCTAssertThrowsError(try DaysOffControl.dates("Dec 24"))
        XCTAssertThrowsError(try DaysOffControl.dates("2026-01-01..2027-06-01"))
        XCTAssertThrowsError(try DaysOffControl.add("2026-12-26..2026-12-27", label: nil, worked: false, to: Settings()))
    }

    func testWorkedHolidayAndRemove() throws {
        let worked = try DaysOffControl.add("2026-12-25", label: nil, worked: true, to: Settings())
        XCTAssertTrue(worked.settings.daysOff.removed.contains("2026-12-25"))
        XCTAssertEqual(worked.description, "working anyway: 2026-12-25")
        let added = try DaysOffControl.add("2026-12-21", label: "PTO", worked: false, to: worked.settings)
        let removed = try DaysOffControl.remove("2026-12-21", from: added.settings)
        XCTAssertFalse(removed.settings.daysOff.added.contains("2026-12-21"))
        XCTAssertNil(removed.settings.dayOffLabels["2026-12-21"])
    }

    func testListShowsLabelsSourcesAndWorkedHolidays() throws {
        let paths = Paths(root: home)
        try JSON.write(ctx.feeds, to: paths.feeds)
        var s = Settings()
        s.noWorkDaysFile = ""
        s.holidayCalendarID = "feed:feed-co"
        s = try DaysOffControl.add("2026-12-21..2026-12-22", label: "Winter break", worked: false, to: s).settings
        let engine = Engine(paths: paths)
        var list = DaysOffControl.list(engine: engine, settings: s, from: "2026-12-01", through: "2026-12-31")
        XCTAssertEqual(list.map(\.date), ["2026-12-21", "2026-12-22", "2026-12-25"])
        XCTAssertEqual(list[0].label, "Winter break")
        XCTAssertEqual(list[0].source, "added in Eevn")
        XCTAssertEqual(list[2].label, "Christmas")
        XCTAssertEqual(list[2].source, "public holidays (Company Holidays)")
        s = try DaysOffControl.add("2026-12-25", label: nil, worked: true, to: s).settings
        list = DaysOffControl.list(engine: engine, settings: s, from: "2026-12-01", through: "2026-12-31")
        XCTAssertEqual(list.last?.off, false)
        XCTAssertEqual(list.last?.source, "working anyway (set in Eevn)")
    }

    func testDaysOffChangesUndo() throws {
        let p = try DaysOffControl.add("2026-12-21..2026-12-23", label: "Trip", worked: false, to: store.load())
        try store.mutate(source: "claude", change: p.description) { $0 = p.settings }
        XCTAssertEqual(store.load().dayOffLabels.count, 3)
        XCTAssertEqual(store.changes().last?.source, "claude")
        try store.undo(source: "test")
        XCTAssertTrue(store.load().daysOff.added.isEmpty)
        XCTAssertTrue(store.load().dayOffLabels.isEmpty)
    }

    func testHoursRoundToTheHalfHourAndAlertsUseTheWindowsRanges() throws {
        _ = try set("work-start", "9:15")
        XCTAssertEqual(store.load().hours.start, 9.5)
        XCTAssertThrowsError(try set("first-alert", "40"))
        XCTAssertThrowsError(try set("second-alert", "250"))
        _ = try set("first-alert", "95")
        XCTAssertEqual(store.load().alertThresholds, [0.95, 1.0])
    }

    func testFeedNamesAreUnique() throws {
        let feeds = FeedStore(paths: Paths(root: home), secrets: MemoryFeedSecrets())
        try feeds.add(name: "Team OOO", address: "https://a.example/t.ics", role: .daysOff)
        XCTAssertThrowsError(try feeds.add(name: "team ooo", address: "https://a.example/u.ics", role: .daysOff))
        XCTAssertEqual(feeds.load().count, 1)
    }

    func testAHolidayChoiceForARemovedFeedFallsBackToTheDefault() throws {
        let paths = Paths(root: home)
        let engine = Engine(paths: paths)
        engine.saveHolidayCache(HolidayCache(calendarID: "cal-hol", calendarTitle: "Holidays", days: ["2026-12-25": "Christmas Day"], at: Date()))
        var s = Settings()
        s.holidayCalendarID = "feed:gone"
        XCTAssertEqual(engine.holidayDays(settings: s), ["2026-12-25": "Christmas Day"])
        XCTAssertTrue(SettingsControl.key("public-holidays")!.get(s, SettingsContext()).hasPrefix("default"))
    }

    func testHourParsing() {
        XCTAssertEqual(SettingsControl.parseHour("8"), 8)
        XCTAssertEqual(SettingsControl.parseHour("17:30"), 17.5)
        XCTAssertEqual(SettingsControl.parseHour("12pm"), 12)
        XCTAssertEqual(SettingsControl.parseHour("12am"), 0)
        XCTAssertEqual(SettingsControl.parseHour("9:15 AM"), 9.25)
        XCTAssertNil(SettingsControl.parseHour("13pm"))
        XCTAssertNil(SettingsControl.parseHour("8:75"))
    }
}
