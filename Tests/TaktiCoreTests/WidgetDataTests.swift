import XCTest
import PaceCore
@testable import TaktiCore

final class WidgetDataTests: XCTestCase {
    private func engine(reading: Bool = true) throws -> (Engine, Date) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-widget-\(UUID().uuidString)")
        let e = Engine(paths: Paths(root: root))
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try e.settingsStore.mutate(source: "test", change: "test") { $0.noWorkDaysFile = ""; $0.holidayCalendarID = "none" }
        let now = ISO8601DateFormatter().date(from: "2026-12-17T19:30:00Z")!
        if reading { e.record(.success(Reading(takenAt: now, usedDollars: 500, limitDollars: 1250, source: "oauth")), now: now) }
        return (e, now)
    }

    func testFileCoversADayAndOldReadingsDim() throws {
        let (e, now) = try engine()
        let f = WidgetFile.build(engine: e, now: now)
        XCTAssertEqual(f.entries.first?.date, now)
        XCTAssertEqual(f.entries.last?.date, now.addingTimeInterval(24 * 3600))
        XCTAssertFalse(f.entries[0].content.stale)
        XCTAssertTrue(f.entries[6].content.stale)
        try JSON.write(f, to: e.paths.widget)
        XCTAssertEqual(JSON.read(WidgetFile.self, from: e.paths.widget), f)
    }

    func testChartTopsOutAtTheTallestBar() throws {
        let (e, now) = try engine()
        let c = WidgetFile.build(engine: e, now: now, offsets: [0]).entries[0].content
        XCTAssertEqual(c.days.map(\.height).max() ?? 0, 1, accuracy: 1e-9)
        XCTAssertTrue(c.days.allSatisfy { $0.height > 0 && $0.fill <= $0.height + 1e-9 })
        XCTAssertFalse(c.caption.contains("height is"))
    }

    func testDueKeepsTheLatestPastEntry() throws {
        let (e, now) = try engine()
        let f = WidgetFile.build(engine: e, now: now)
        XCTAssertEqual(f.due(at: now.addingTimeInterval(700)).first?.date, now.addingTimeInterval(600))
        XCTAssertEqual(f.due(at: now.addingTimeInterval(90 * 3600)).count, 1)
        XCTAssertEqual(f.due(at: now.addingTimeInterval(-60)).count, f.entries.count)
    }

    func testFirstRunHasGrayBarsAndNoTick() throws {
        let (e, now) = try engine(reading: false)
        let c = WidgetFile.build(engine: e, now: now, offsets: [0]).entries[0].content
        XCTAssertTrue(c.firstRun)
        XCTAssertFalse(c.stale)
        XCTAssertNil(c.tick)
        XCTAssertFalse(c.days.isEmpty)
    }

    func testCaptionAndHeadlineSplit() throws {
        XCTAssertEqual(WidgetContent.caption("Workday 13 of 23 \u{2022} half day, ends 12:30 PM", workday: true), "Workday 13 of 23")
        XCTAssertEqual(WidgetContent.caption("Day off \u{2022} 10 workdays left \u{2022} height is each day\u{2019}s spend", workday: false),
                       "Day off \u{2022} 10 workdays left")
        let (e, now) = try engine()
        var c = WidgetFile.build(engine: e, now: now, offsets: [0]).entries[0].content
        c.headline = "$27 left today"
        XCTAssertEqual(c.amountAndRest.amount, "$27")
        XCTAssertEqual(c.amountAndRest.rest, "left today")
        c.headline = "Month done"
        XCTAssertNil(c.amountAndRest.amount)
    }
}
