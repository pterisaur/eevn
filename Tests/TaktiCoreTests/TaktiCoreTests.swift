import XCTest
@testable import TaktiCore
import PaceCore

final class TaktiCoreTests: XCTestCase {
    var dir: URL!
    var engine: Engine!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("takti-\(UUID().uuidString)")
        engine = Engine(paths: Paths(root: dir))
        try? engine.settingsStore.mutate(source: "test", change: "no imports") { $0.noWorkDaysFile = "" }
    }

    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testOAuthExtraUsageIsCents() throws {
        let body = #"{"five_hour":null,"extra_usage":{"is_enabled":true,"monthly_limit":125000,"used_credits":50000,"utilization":40.0}}"#
        let r = try OAuthUsage.parse(Data(body.utf8), at: d("2026-12-10T18:00:00Z"))
        XCTAssertEqual(r.usedDollars, 500, accuracy: 1e-9)
        XCTAssertEqual(r.limitDollars, 1250)
        XCTAssertEqual(r.cycleResetsAt, d("2027-01-01T00:00:00Z"))
        XCTAssertThrowsError(try OAuthUsage.parse(Data(#"{"five_hour":{}}"#.utf8), at: Date()))
    }

    func testSpendOnlyResponseKeepsExactSpendAndUsesCapSetting() throws {
        let body = #"{"extra_usage":{"is_enabled":true,"monthly_limit":null,"used_credits":50000}}"#
        let r = try OAuthUsage.parse(Data(body.utf8), at: d("2026-12-10T18:00:00Z"), capFallbackDollars: 1250)
        XCTAssertEqual(r.usedDollars, 500, accuracy: 1e-9)
        XCTAssertEqual(r.limitDollars, 1250)
        XCTAssertNotNil(r.note)
        engine.record(.success(r), now: d("2026-12-10T18:00:00Z"))
        XCTAssertNotNil(engine.status(now: d("2026-12-10T18:01:00Z")).reading?.note)
    }

    func testCodexBarSnapshotFixtureParses() throws {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("codexbar-snapshot-2026-12-14.json")
        let r = try CodexBarSnapshot.read(url: f, capDollars: 1250, now: d("2026-12-14T18:00:00Z"))
        XCTAssertEqual(r.usedDollars, 0.5 * 1250, accuracy: 0.01)
        XCTAssertNotNil(r.resetsAt)
    }

    func testSnapshotFallbackUsesPercentTimesCapSetting() throws {
        let f = dir.appendingPathComponent("snap.json")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let snap = #"{"entries":[{"provider":"claude","updatedAt":"2026-12-10T18:00:00Z","usageRows":[{"id":"extraUsage","title":"Monthly cap","window":{"usedPercent":42.59,"resetsAt":"2027-01-01T00:00:00Z"}}]}]}"#
        try snap.write(to: f, atomically: true, encoding: .utf8)
        let r = try CodexBarSnapshot.read(url: f, capDollars: 1250, now: d("2026-12-10T19:00:00Z"))
        XCTAssertEqual(r.usedDollars, 532.375, accuracy: 1e-9)
        XCTAssertEqual(r.source, "snapshot")
        XCTAssertThrowsError(try CodexBarSnapshot.read(url: f, capDollars: 1250, now: d("2026-12-12T19:00:00Z")))
    }

    func testLocalCostParse() {
        let body = #"[{"provider":"claude","daily":[{"date":"2026-12-12","totalCost":19.12}]}]"#
        XCTAssertEqual(LocalCost.parse(Data(body.utf8), date: "2026-12-12")?.dollars, 19.12)
        XCTAssertEqual(LocalCost.parse(Data(body.utf8), date: "2026-12-11")?.dollars, 0)
    }

    func testStatusUsesYesterdaysLastReadingAsSpendBeforeToday() {
        engine.record(.success(Reading(takenAt: d("2026-12-10T23:55:00Z"), usedDollars: 500, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-11T06:30:00Z"), usedDollars: 510, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 560, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2026-12-11T19:01:00Z"))
        XCTAssertEqual(s.today?.spendBeforeTodayDollars, 510)
        XCTAssertEqual(s.today?.spentBasis, .history)
        XCTAssertEqual(s.today?.spentDollars, 50)
        // Fri Dec 11 is workday 9 of 23; 14 workdays after it (no days off recorded).
        XCTAssertEqual(s.plan?.workdayIndex, 9)
        XCTAssertEqual(s.plan?.futureWorkdays.count, 14)
        // $510 before today is past the plan ($434.78), so no carryover: the allowance is the plan share.
        XCTAssertEqual(s.today!.allowanceDollars!, ((1250.0 / 23) * 100).rounded() / 100)
        XCTAssertEqual(s.today?.carryoverDollars, 0)
        XCTAssertFalse(s.stale)
        XCTAssertTrue(FileManager.default.fileExists(atPath: engine.paths.status.path))
    }

    func testFirstDayFallsBackToLocalEstimate() {
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 560, limitDollars: 1250, source: "oauth")))
        engine.saveLocalToday(LocalToday(date: "2026-12-11", dollars: 40, at: Date()))
        let s = engine.status(now: d("2026-12-11T19:01:00Z"))
        XCTAssertEqual(s.today?.spentBasis, .localEstimate)
        XCTAssertEqual(s.today?.spentDollars, 40)
    }

    func testFailedFetchKeepsLastReadingButMarksStale() {
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 560, limitDollars: 1250, source: "oauth")),
                      now: d("2026-12-11T19:00:00Z"))
        engine.record(.failure(FetchError("boom")), now: d("2026-12-11T19:05:00Z"))
        let s = engine.status(now: d("2026-12-11T19:06:00Z"))
        XCTAssertTrue(s.stale)
        XCTAssertTrue(s.menuText.hasSuffix("?"))
        XCTAssertNotNil(s.display.notice)
        XCTAssertEqual(s.reading?.usedDollars, 560)
        XCTAssertEqual(engine.dueAlerts(s, thresholds: [0.8, 1.0]), [])
    }

    func testAlertsFireOncePerDay() {
        engine.record(.success(Reading(takenAt: d("2026-12-10T23:55:00Z"), usedDollars: 500, limitDollars: 1250, source: "oauth")))
        // Allowance is the plan share ($54.35); spend 45 today = 83%.
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 545, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2026-12-11T19:01:00Z"))
        XCTAssertEqual(s.state, "ahead")
        XCTAssertEqual(engine.dueAlerts(s, thresholds: [0.8, 1.0]), [0.8])
        XCTAssertEqual(engine.dueAlerts(s, thresholds: [0.8, 1.0]), [])
    }

    func testAlertRecordedOnlyOnceShown() {
        engine.record(.success(Reading(takenAt: d("2026-12-10T23:55:00Z"), usedDollars: 500, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 545, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2026-12-11T19:01:00Z"))
        let date = s.today!.date
        // Checking records nothing: a notification macOS dropped is tried again.
        XCTAssertEqual(engine.pendingAlerts(s, thresholds: [0.8, 1.0]), [0.8])
        XCTAssertEqual(engine.pendingAlerts(s, thresholds: [0.8, 1.0]), [0.8])
        XCTAssertEqual(engine.firedToday(date: date), [])
        XCTAssertEqual(AlertTest.skipReason(.first, status: s, settings: Settings(), fired: []), nil)
        engine.recordFired([0.8], date: date)
        XCTAssertEqual(engine.pendingAlerts(s, thresholds: [0.8, 1.0]), [])
        XCTAssertEqual(AlertTest.skipReason(.first, status: s, settings: Settings(), fired: engine.firedToday(date: date)), "already shown today")
        XCTAssertEqual(AlertTest.skipReason(.second, status: s, settings: Settings(), fired: [0.8]),
                       "below its threshold (83% of today's allowance used, alert at 100%)")
        XCTAssertEqual(AlertTest.skipReason(.over, status: s, settings: Settings(), fired: []),
                       "auto re-pace is off (this alert is for auto re-pace; the first and second alerts apply)")
        // Permission, as the app writes it, comes through in status.json.
        try? JSON.write(NotificationState(state: "denied"), to: engine.paths.notifications)
        let n = engine.status(now: d("2026-12-11T19:01:00Z")).notifications
        XCTAssertEqual(n?.state, "denied")
        XCTAssertEqual(n?.allowsAlerts, false)
        XCTAssertEqual(n?.summary, "notifications are turned off for Takti; allow them in System Settings \u{203A} Notifications \u{203A} Takti")
    }

    func testSkipReasonsOffDayAndStale() {
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 560, limitDollars: 1250, source: "oauth")),
                      now: d("2026-12-11T19:00:00Z"))
        engine.record(.failure(FetchError("boom")), now: d("2026-12-11T19:05:00Z"))
        let s = engine.status(now: d("2026-12-11T19:06:00Z"))
        XCTAssertEqual(AlertTest.skipReason(.first, status: s, settings: Settings(), fired: []), "the reading is stale")
    }

    func testUndoWalksBackOneChangeAtATime() throws {
        let s = engine.settingsStore
        try s.mutate(source: "cli", change: "A") { $0.daysOff.add("2026-12-14") }
        try s.mutate(source: "cli", change: "B") { $0.daysOff.add("2026-12-15") }
        try s.undo(source: "app")
        try s.mutate(source: "cli", change: "C") { $0.hours = WorkHours(start: 9, end: 17) }
        XCTAssertEqual(try s.undo(source: "app").change, "C")
        XCTAssertEqual(s.load().hours, .standard)
        XCTAssertEqual(try s.undo(source: "app").change, "A")
        XCTAssertEqual(s.load().daysOff.added, [])
        XCTAssertEqual(try s.undo(source: "app").change, "no imports")  // setUp's change
        XCTAssertThrowsError(try s.undo(source: "app"))
    }

    func testSeriesMeasuresBracketedDaysAndEstimatesTheRest() {
        let cal = WorkCalendar(daysOff: [])
        let history = [
            HistoryEntry(t: d("2026-12-10T06:59:00Z"), used: 400, limit: 1250, source: "oauth"),  // Dec 9, 11:59pm Denver
            HistoryEntry(t: d("2026-12-10T20:00:00Z"), used: 430, limit: 1250, source: "oauth"),
            HistoryEntry(t: d("2026-12-11T06:59:00Z"), used: 450, limit: 1250, source: "oauth"),
            HistoryEntry(t: d("2026-12-11T19:00:00Z"), used: 470, limit: 1250, source: "oauth"),
        ]
        let local = LocalReport(at: Date(), days: [.init(date: "2026-12-09", dollars: 35, models: [])], models: [], projects: [])
        let r = Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 470, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history, local: local, calendar: cal, now: d("2026-12-11T19:05:00Z"))
        XCTAssertEqual(pts.first?.date, "2026-12-01")
        XCTAssertEqual(pts.last?.date, "2026-12-11")
        let dec10 = pts.first { $0.date == "2026-12-10" }!
        // Readings at 11:59 PM: one minute of each gap falls on the day before or after.
        XCTAssertEqual(dec10.dollars, 50, accuracy: 0.1)
        XCTAssertFalse(dec10.estimated)
        XCTAssertEqual(pts.last!.dollars, 20, accuracy: 0.1)
        XCTAssertTrue(pts.last!.isToday)
        let dec9 = pts.first { $0.date == "2026-12-09" }!
        XCTAssertTrue(dec9.estimated)
        XCTAssertEqual(dec9.dollars, 35)
        XCTAssertNil(pts.first { $0.date == "2026-12-05" }!.allowance)
        // Dec 10 allowance: (1250 - 400) / 16 workdays left (Dec 10-11, 14-18, 21-25, 28-31).
        XCTAssertEqual(dec10.allowance!, 850.0 / 16, accuracy: 0.01)
    }

    func testMissingNoWorkDaysFileIsNotSavedAsNoImport() throws {
        var s = Settings()
        s.noWorkDaysFile = nil
        let data = try JSON.encoder.encode(s)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("noWorkDaysFile"))
        let back = try JSON.decoder.decode(Settings.self, from: data)
        XCTAssertEqual(back.noWorkDaysFile, Settings.defaultNoWorkDaysFile())
        s.noWorkDaysFile = ""
        XCTAssertEqual(try JSON.decoder.decode(Settings.self, from: JSON.encoder.encode(s)).noWorkDaysFile, "")
    }

    func testDayAfterAGapIsEstimatedNotMeasured() {
        let cal = WorkCalendar(daysOff: [])
        let history = [
            HistoryEntry(t: d("2026-12-08T20:00:00Z"), used: 300, limit: 1250, source: "oauth"),  // Dec 8 midday
            HistoryEntry(t: d("2026-12-10T20:00:00Z"), used: 420, limit: 1250, source: "oauth"),  // app off all Dec 9
        ]
        let r = Reading(takenAt: d("2026-12-10T20:00:00Z"), usedDollars: 420, limitDollars: 1250, source: "oauth")
        let pts = DailySeries.build(reading: r, history: history, local: nil, calendar: cal, now: d("2026-12-10T21:00:00Z"))
        // Readings bracket Dec 9 and today, so both are measured: the $120 between the two
        // readings (48 hours, no logs) is split by time: Dec 8 11 h, Dec 9 24 h, Dec 10 13 h.
        // Dec 8 has no reading before it, so it stays estimated.
        XCTAssertTrue(pts.first { $0.date == "2026-12-08" }!.estimated)
        XCTAssertFalse(pts.first { $0.date == "2026-12-09" }!.estimated)
        XCTAssertEqual(pts.first { $0.date == "2026-12-09" }!.dollars, 60, accuracy: 1e-9)
        XCTAssertFalse(pts.first { $0.date == "2026-12-10" }!.estimated)
        XCTAssertEqual(pts.first { $0.date == "2026-12-10" }!.dollars, 32.5, accuracy: 1e-9)
    }

    func testLocalReportParsesProjectGrouping() {
        let body = #"[{"provider":"claude","daily":[{"date":"2026-12-12","totalCost":5,"modelBreakdowns":[{"modelName":"claude-sonnet-5-5","cost":4},{"modelName":"claude-haiku-5-5","cost":1}]}],"projects":[{"name":"B","totalCost":2},{"name":"A","totalCost":3}]}]"#
        let r = LocalReport.parse(Data(body.utf8), at: Date())!
        XCTAssertEqual(r.projects.map(\.name), ["A", "B"])
        XCTAssertEqual(r.models.first?.name, "claude-sonnet-5-5")
        XCTAssertEqual(r.dollars(on: "2026-12-12"), 5)
    }

    func testControlChangesAreLoggedWithSource() throws {
        engine.record(.success(Reading(takenAt: d("2026-12-11T19:00:00Z"), usedDollars: 560, limitDollars: 1250, source: "oauth")))
        try engine.settingsStore.mutate(source: "claude", change: "day off added: 2026-12-18") { $0.daysOff.add("2026-12-18") }
        let b = try engine.repace(source: "claude", now: d("2026-12-11T19:01:00Z"))
        XCTAssertEqual(b.date, "2026-12-11")
        let s = engine.status(now: d("2026-12-11T19:02:00Z"))
        XCTAssertEqual(s.plan?.mode, .repaced)
        XCTAssertEqual(s.settings.daysOffThisCycle, ["2026-12-18"])
        XCTAssertEqual(engine.settingsStore.changes().filter { $0.source == "claude" }.count, 2)
    }
}
