import XCTest
@testable import TaktiCore

final class AxisLabelsTests: XCTestCase {
    func testEveryDayWhenThereIsRoom() {
        // 31 days in 900 pt: 29 pt a bar, labels 14 pt wide.
        XCTAssertEqual(AxisLabels.step(count: 31, plotWidth: 900, labelWidth: 14), 1)
        XCTAssertEqual(AxisLabels.indices(count: 31, step: 1, today: 14).count, 31)
    }

    func testThinsToARegularStep() {
        // 31 days in 400 pt: 12.9 pt a bar, so every 2nd day.
        XCTAssertEqual(AxisLabels.step(count: 31, plotWidth: 400, labelWidth: 14), 2)
        XCTAssertEqual(AxisLabels.step(count: 31, plotWidth: 250, labelWidth: 14), 3)
    }

    func testFirstDayAndTodayAlwaysLabeled() {
        let i = AxisLabels.indices(count: 31, step: 3, today: 13)
        XCTAssertTrue(i.contains(0))
        XCTAssertTrue(i.contains(13))
        // Neighbors on the grid closer than one step to today are dropped.
        XCTAssertFalse(i.contains(12))
        XCTAssertFalse(i.contains(15))
        XCTAssertTrue(i.contains(9))
        XCTAssertTrue(i.contains(18))
    }
}
