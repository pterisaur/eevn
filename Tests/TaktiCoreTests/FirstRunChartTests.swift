import XCTest
@testable import TaktiCore

/// First run (no reading yet): the popover's gray stand-in bars from the comp.
final class FirstRunChartTests: XCTestCase {
    func testPlaceholderHasOneGrayBarPerWorkdayWithTheLineInFront() {
        let days = ["2026-12-14", "2026-12-15", "2026-12-16"]
        let m = ChartModel.placeholder(days: days, today: "2026-12-15")
        XCTAssertTrue(m.placeholder)
        XCTAssertEqual(m.days.map(\.date), days)
        XCTAssertEqual(m.days.map(\.kind), [.future, .today, .future])
        XCTAssertEqual(m.days[1].fillHeight, 0, "today's column is empty and gray")
        XCTAssertTrue(m.lineInFront, "every bar sits at the even-share line, so the line is drawn in front")
    }
}
