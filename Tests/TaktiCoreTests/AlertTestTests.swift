import XCTest
@testable import TaktiCore

final class AlertTestTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(AlertTest.parse(nil), AlertTest.Kind.allCases)
        XCTAssertEqual(AlertTest.parse(""), AlertTest.Kind.allCases)
        XCTAssertEqual(AlertTest.parse("over"), [.over])
        XCTAssertEqual(AlertTest.parse("Ahead"), [.ahead])
        XCTAssertEqual(AlertTest.parse("second"), [.second])
        XCTAssertNil(AlertTest.parse("drift"))
        XCTAssertEqual(AlertTest.names, "over, low, first, second, ahead")
    }

    func testSampleTextFromFixtureNumbers() {
        let n = AlertTest.Numbers(plan: nil, thresholds: [])
        XCTAssertEqual(n, .fixture)
        XCTAssertEqual(AlertTest.text(.over, n), AlertText(
            title: "Claude budget: today went over (test)",
            body: "$132 of $131. Re-paced: $52 a day from tomorrow."))
        XCTAssertEqual(AlertTest.text(.low, n), AlertText(
            title: "Claude budget: daily allowance below half the plan (test)",
            body: "$54 a day now; the plan was $120."))
        XCTAssertEqual(AlertTest.text(.first, n), AlertText(
            title: "Claude budget: 80% of today used (test)",
            body: "$26 left of $131 today."))
        XCTAssertEqual(AlertTest.text(.second, n), AlertText(
            title: "Claude budget: today's allowance is used up (test)",
            body: "Spent $131 of $131. More today comes off the end of the month."))
        XCTAssertEqual(AlertTest.text(.ahead, n), AlertText(
            title: "Claude budget: 2.5 workdays ahead of pace (test)",
            body: "Ahead-of-pace alert. Re-pace to spread what's left over the remaining workdays."))
    }

    func testSampleUsesTheSettingsThresholds() {
        let n = AlertTest.Numbers(plan: nil, thresholds: [1.5, 0.6])
        XCTAssertEqual(n.thresholds, [0.6, 1.5])
        XCTAssertEqual(AlertTest.text(.first, n).title, "Claude budget: 60% of today used (test)")
        XCTAssertEqual(AlertTest.text(.second, n).body, "Spent $197 of $131. More today comes off the end of the month.")
    }
}
