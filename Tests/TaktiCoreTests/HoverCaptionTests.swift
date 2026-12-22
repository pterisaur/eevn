import AppKit
import XCTest
import PaceCore
@testable import TaktiCore

/// The hover caption: one fixed line above each chart, never truncated.
final class HoverCaptionTests: XCTestCase {
    func point(_ date: String, _ dollars: Double, workday: Bool = true, est: Bool = false, today: Bool = false,
               none: Bool = false) -> DayPoint {
        DayPoint(date: date, dollars: dollars, allowance: nil, isWorkday: workday, estimated: est, isToday: today, noReading: none)
    }

    func plan(half: [String] = [], carry: Double = 0) -> PlanResult {
        let days = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-07", "2026-12-08", "2026-12-24"]
        var p = Plan.compute(PlanInputs(cap: 1250, workdays: days, today: "2026-12-08", dayFraction: 0.5,
                                        spendBeforeToday: 200, spendNow: 230))
        p.halfDays = half
        p.carryover = carry
        return p
    }

    func testDetailsCaptions() {
        XCTAssertEqual(HoverCaption.details(point("2026-12-02", 41.2), plan: plan()), "Wed Dec 2 \u{2022} $41.20 spent \u{2022} 3% of cap")
        XCTAssertEqual(HoverCaption.details(point("2026-12-03", 38, est: true), plan: plan()), "Thu Dec 3 \u{2022} $38.00 spent (est.) \u{2022} 3% of cap")
        XCTAssertEqual(HoverCaption.details(point("2026-12-05", 0, workday: false), plan: plan()), "Sat Dec 5 \u{2022} day off \u{2022} $0.00 spent")
        XCTAssertEqual(HoverCaption.details(point("2026-12-24", 12, today: false), plan: plan(half: ["2026-12-24"])),
                       "Thu Dec 24 \u{2022} half day \u{2022} $12.00 spent \u{2022} 1% of cap")
        XCTAssertEqual(HoverCaption.details(point("2026-12-08", 30, today: true), plan: plan(carry: 64)),
                       "Today, Tue Dec 8 \u{2022} $30.00 spent \u{2022} 2% of cap \u{2022} $64 carried over")
        XCTAssertEqual(HoverCaption.details(point("2026-12-04", 0, none: true), plan: plan()), "Fri Dec 4 \u{2022} no reading")
    }

    func testPopoverCaptionMarksHalfDays() {
        let p = plan(half: ["2026-12-24"])
        let m = ChartModel.build(plan: p, series: [])
        let last = m.days.last!
        XCTAssertTrue(last.tooltip.hasPrefix("Thu Dec 24 \u{2022} half day \u{2022} "), last.tooltip)
    }

    /// The longest popover captions, at the widest dates and amounts, fit the 308 pt line at 10 pt.
    func testLongestPopoverCaptionFits() {
        let font = NSFont.systemFont(ofSize: HoverCaption.popoverFontSize)
        let longest = Self.longestPopoverCaptions()
        for s in longest {
            let w = (s as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(w, HoverCaption.popoverWidth, s)
        }
    }

    /// The worst cases: a Wednesday in a long-named month, four-digit amounts, a half day.
    static func longestPopoverCaptions() -> [String] {
        let d = "Wed Sep 30 \u{2022} half day"
        return [
            "\(d) \u{2022} $1,250 of $1,250 left",
            "\(d) \u{2022} $1,250 + $1,250 carried over",
            "\(d) \u{2022} $1,250 of $1,250 so far",
            "\(d) \u{2022} no budget left",
            "\(d) \u{2022} $1,250.00",
        ]
    }
}
