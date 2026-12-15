import XCTest
@testable import TaktiCore
@testable import PaceCore

/// Calendar feeds: ICS parsing from fixture files, keyword matching, the feed store
/// (addresses only in the secret store) and syncing with a fake fetcher. No network,
/// except the one opt-in live test.
final class FeedTests: XCTestCase {
    func fixture(_ name: String) throws -> String {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(name)
        return try String(contentsOf: u, encoding: .utf8)
    }

    func parse(_ name: String) throws -> ICSParse {
        ICSImport.parse(try fixture(name), from: "2025-01-01", through: "2027-12-31")
    }

    func days(_ p: ICSParse, _ summary: String) -> [String] {
        p.events.filter { $0.summary == summary }.flatMap(\.days)
    }

    // MARK: Parsing

    func testSingleAndMultiDayAllDayEvents() throws {
        let p = try parse("ics-company-holidays.ics")
        XCTAssertEqual(days(p, "Christmas Day"), ["2026-12-25"])
        XCTAssertEqual(days(p, "Winter break, office closed"), ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01"])
        XCTAssertEqual(days(p, "Thanksgiving"), ["2026-11-26"], "a bare 8-digit DTSTART is all-day")
    }

    func testTimedAndCancelledEventsAreNotDaysOff() throws {
        let p = try parse("ics-company-holidays.ics")
        XCTAssertTrue(days(p, "Holiday party").isEmpty)
        XCTAssertTrue(days(p, "Cancelled holiday").isEmpty)
        XCTAssertEqual(p.timedEvents, 1)
    }

    func testYearlyRuleWithAnExceptionDate() throws {
        let p = try parse("ics-recurring.ics")
        XCTAssertEqual(days(p, "Independence Day"), ["2025-07-04", "2027-07-04"])
    }

    func testWeeklyByDayWithCount() throws {
        let p = try parse("ics-recurring.ics")
        XCTAssertEqual(days(p, "PTO"), ["2026-12-01", "2026-12-04", "2026-12-08", "2026-12-11"])
    }

    func testMonthlyIntervalUntil() throws {
        let p = try parse("ics-recurring.ics")
        XCTAssertEqual(days(p, "OOO (recharge day)"), ["2026-10-15", "2026-12-15", "2027-02-15"])
    }

    func testDailyCountWithAMovedOccurrence() throws {
        let p = try parse("ics-recurring.ics")
        XCTAssertEqual(days(p, "No work: offsite"), ["2026-12-07", "2026-12-09"])
        XCTAssertEqual(days(p, "No work: offsite (moved)"), ["2026-12-09"])
    }

    func testUnsupportedRuleKeepsOnlyItsFirstDateAndIsCounted() throws {
        let p = try parse("ics-recurring.ics")
        XCTAssertEqual(days(p, "Thanksgiving"), ["2026-11-26"])
        XCTAssertEqual(p.unsupportedRules, 1)
    }

    func testOldImportStillWorks() throws {
        let d = ICSImport.days(from: try fixture("ics-company-holidays.ics"), matching: "christmas")
        XCTAssertEqual(d, ["2026-12-25"])
    }

    // MARK: Keywords

    func testKeywordsMatchWholeWordsInAnyCase() {
        let k = Keywords.defaults
        XCTAssertTrue(Keywords.matches("pto friday", k))
        XCTAssertTrue(Keywords.matches("Out of Office: dentist", k))
        XCTAssertTrue(Keywords.matches("No work: offsite", k))
        XCTAssertFalse(Keywords.matches("Laptop photo day", k), "PTO inside laptop is not PTO")
        XCTAssertFalse(Keywords.matches("Team sync", k))
    }

    func testDaysOffFeedKeepsOnlyKeywordEventsAndHolidayFeedKeepsAll() throws {
        let text = try fixture("ics-recurring.ics")
        let off = FeedSync.days(from: text, role: .daysOff, keywords: Keywords.defaults).days
        XCTAssertEqual(off["2026-12-01"], ["PTO"])
        XCTAssertNil(off["2026-12-11"]?.first { $0.contains("photo") })
        let hol = FeedSync.days(from: try fixture("ics-company-holidays.ics"), role: .holidays, keywords: []).days
        XCTAssertEqual(hol["2026-12-25"], ["Christmas Day"])
        XCTAssertEqual(hol["2026-12-29"], ["Winter break, office closed"])
    }

    // MARK: Addresses and the store

    func testWebcalBecomesHttpsAndOtherSchemesAreRejected() {
        XCTAssertEqual(FeedSync.normalize("webcal://example.com/a.ics")?.absoluteString, "https://example.com/a.ics")
        XCTAssertEqual(FeedSync.normalize(" https://example.com/a.ics ")?.absoluteString, "https://example.com/a.ics")
        XCTAssertNil(FeedSync.normalize("file:///etc/passwd"))
        XCTAssertNil(FeedSync.normalize("not a url"))
    }

    func testRedactHidesAddresses() {
        XCTAssertEqual(Redact.addresses("failed: https://calendar.example/private-abc/basic.ics (timeout)"),
                       "failed: [address hidden] (timeout)")
        XCTAssertEqual(Redact.addresses("webcal://x.example/y"), "[address hidden]")
    }

    func tempHome() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("takti-feeds-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    func allText(_ dir: URL) -> String {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    func testAddressesNeverReachTaktisFiles() async throws {
        let home = tempHome()
        let engine = Engine(paths: Paths(root: home))
        let secrets = MemoryFeedSecrets()
        let store = FeedStore(paths: engine.paths, secrets: secrets)
        let secret = "https://calendar.example/ical/private-SECRET123/basic.ics"
        let f = try store.add(name: "Company Holidays", address: secret, role: .holidays)
        XCTAssertEqual(secrets.address(for: f.id), secret)
        try engine.settingsStore.mutate(source: "test", change: "holidays set to Company Holidays") { $0.holidayCalendarID = "feed:\(f.id)" }
        await FeedSync.sync(f, store: store, keywords: []) { _ in
            throw FetchError("Couldn't reach \(secret)")
        }
        engine.status()
        let text = allText(home)
        XCTAssertFalse(text.contains("SECRET123"), "the address leaked into a file")
        XCTAssertFalse(text.contains("calendar.example"))
        XCTAssertEqual(store.load().first?.lastError, "Couldn't reach [address hidden]")
    }

    func testHolidayFeedReplacesTheMacHolidaysAndDaysOffFeedsAdd() async throws {
        let home = tempHome()
        let engine = Engine(paths: Paths(root: home))
        let store = FeedStore(paths: engine.paths, secrets: MemoryFeedSecrets())
        engine.saveHolidayCache(HolidayCache(calendarID: "mac", calendarTitle: "Holidays",
                                             days: ["2026-12-25": "Christmas", "2026-11-11": "Veterans Day"], at: Date()))
        let hol = try store.add(name: "Company Holidays", address: "https://a.example/h.ics", role: .holidays)
        let off = try store.add(name: "Work", address: "webcal://a.example/w.ics", role: .daysOff)
        let holidaysText = try fixture("ics-company-holidays.ics")
        let offText = try fixture("ics-recurring.ics")
        await FeedSync.sync(hol, store: store, keywords: []) { _ in holidaysText }
        await FeedSync.sync(off, store: store, keywords: Keywords.defaults) { _ in offText }

        XCTAssertTrue(engine.holidays.contains("2026-11-11"), "Mac holidays until a feed is chosen")
        try engine.settingsStore.mutate(source: "test", change: "holidays from feed") { $0.holidayCalendarID = "feed:\(hol.id)" }
        let h = engine.holidays
        XCTAssertFalse(h.contains("2026-11-11"), "a chosen holiday feed replaces the Mac's holidays")
        XCTAssertTrue(h.contains("2026-12-25"))
        XCTAssertTrue(h.contains("2026-12-01"), "PTO from the days-off feed")
        XCTAssertEqual(engine.calendarDaysOff()["2026-12-01"], ["PTO (Work)"])

        store.update(off.id) { $0.enabled = false }
        XCTAssertFalse(engine.holidays.contains("2026-12-01"))
        XCTAssertNotNil(store.load().first { $0.id == hol.id }?.lastSyncAt)
    }

    func testWorkThisDayAnywayWinsOverAFeed() async throws {
        let home = tempHome()
        let engine = Engine(paths: Paths(root: home))
        let store = FeedStore(paths: engine.paths, secrets: MemoryFeedSecrets())
        let hol = try store.add(name: "Company Holidays", address: "https://a.example/h.ics", role: .holidays)
        let text = try fixture("ics-company-holidays.ics")
        await FeedSync.sync(hol, store: store, keywords: []) { _ in text }
        try engine.settingsStore.mutate(source: "test", change: "feed") { $0.holidayCalendarID = "feed:\(hol.id)" }
        XCTAssertTrue(engine.calendar().daysOff.contains("2026-12-25"))
        try engine.settingsStore.mutate(source: "test", change: "work anyway") { $0.daysOff.workAnyway("2026-12-25") }
        XCTAssertFalse(engine.calendar().daysOff.contains("2026-12-25"))
    }

    func testAFeedIsDueEverySixHours() {
        var f = CalendarFeed(name: "x", role: .daysOff)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(f.due(now: t))
        f.lastAttemptAt = t
        XCTAssertFalse(f.due(now: t.addingTimeInterval(5 * 3600)))
        XCTAssertTrue(f.due(now: t.addingTimeInterval(6 * 3600)))
    }

    func testAddRejectsANonCalendarAddressAndAnEmptyName() {
        let store = FeedStore(paths: Paths(root: tempHome()), secrets: MemoryFeedSecrets())
        XCTAssertThrowsError(try store.add(name: "X", address: "ftp://a.example/x.ics", role: .daysOff))
        XCTAssertThrowsError(try store.add(name: " ", address: "https://a.example/x.ics", role: .daysOff))
        XCTAssertTrue(store.load().isEmpty)
    }

    // MARK: Live (opt-in)

    /// TAKTI_LIVE_ICS=1 fetches Google's public US holidays calendar (never a private address).
    func testLivePublicGoogleHolidaysCalendar() async throws {
        try XCTSkipUnless(Env.all["TAKTI_LIVE_ICS"] == "1", "set TAKTI_LIVE_ICS=1 to run")
        let address = "https://calendar.google.com/calendar/ical/en.usa%23holiday%40group.v.calendar.google.com/public/basic.ics"
        let text = try await FeedSync.fetch(address)
        let p = ICSImport.parse(text)
        let r = FeedSync.days(from: text, role: .holidays, keywords: [])
        print("live: \(p.events.count) all-day events, \(r.days.count) dates, \(p.unsupportedRules) unsupported rules, \(p.timedEvents) timed")
        XCTAssertGreaterThan(r.days.count, 20)
        XCTAssertTrue(r.days.values.flatMap { $0 }.contains { $0.contains("Christmas") })
    }
}
