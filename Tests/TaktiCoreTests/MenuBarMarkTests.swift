import XCTest
@testable import TaktiCore
import PaceCore

/// The menu bar mark's states: bars lit, the gauge's fill, and what empties out of budget.
final class MenuBarMarkTests: XCTestCase {
    func testBarsLitByPace() {
        XCTAssertEqual(MenuBarMarkState.allCases.map(\.litBars), [3, 2, 1, 1, 0])
    }

    /// The gauge shows the headroom left, like the bars: full behind, emptying as pace runs
    /// ahead; out of budget it is an empty pale ring. Far ahead keeps a 15% sliver, visible at 11 pt.
    func testGaugeEmptiesByPace() {
        XCTAssertEqual(MenuBarMarkState.allCases.map(\.ringFill), [1, 0.67, 0.33, 0.15, 0])
        XCTAssertEqual(MenuBarMarkState.allCases.filter { $0.ringFill == 0 }, [.out])
        XCTAssertGreaterThanOrEqual(MenuBarMarkState.farAhead.ringFill, 0.15)
        XCTAssertEqual(MenuBarMarkState.paleAlpha, 0.28)
    }

    /// Every mark with a fill (bars and gauge) empties step by step, never fuller, from behind
    /// through on pace, ahead and far ahead to out of budget, so the shapes can't drift apart.
    func testEveryFilledMarkEmptiesTheSameWay() {
        let order: [MenuBarMarkState] = [.behind, .onPace, .ahead, .farAhead, .out]
        XCTAssertEqual(MenuBarMarkState.allCases, order)
        for shape in ["bars", "gauge"] {
            let fills = order.map { $0.fill(shape) }
            for (a, b) in zip(fills, fills.dropFirst()) { XCTAssertLessThanOrEqual(b, a, "\(shape) \(fills)") }
            XCTAssertEqual(fills.first, 1, shape)
            XCTAssertEqual(fills.last, 0, shape)
        }
    }

    /// The menu bar backgrounds the glyph sheet uses, with the text color on each.
    static let bars: [(name: String, dark: Bool, bg: RGB, ink: RGB)] = [
        ("light", false, RGB(227, 227, 227), RGB(28, 28, 31)), ("dark", true, RGB(43, 43, 46), RGB(245, 245, 247)),
    ]

    static func pale(_ c: RGB, over bg: RGB) -> RGB {
        let a = MenuBarMarkState.paleAlpha
        func m(_ x: Int, _ y: Int) -> Int { Int((Double(x) * a + Double(y) * (1 - a)).rounded()) }
        return RGB(m(c.r, bg.r), m(c.g, bg.g), m(c.b, bg.b))
    }

    /// A pale bar (the text color, in color mode too) must still show at 1x on both menu bars: the text color
    /// at `paleAlpha`, as a contrast ratio against the bar. Measured 1.79 light and 2.39 dark
    /// at 0.28; the floor catches a lighter tint, not a WCAG bar (pale parts carry no meaning
    /// the lit bars do not).
    func testPaleTintShowsOnBothMenuBars() {
        for b in Self.bars {
            XCTAssertGreaterThanOrEqual(Palette.contrast(Self.pale(b.ink, over: b.bg), b.bg), 1.7, b.name)
        }
    }


    /// A never-set shape preference is bars; a saved choice is kept; a saved metronome is the gauge.
    func testUnsetShapeIsBarsAndSavedChoiceWins() {
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: nil), "bars")
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "unknown"), "bars")
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "metronome"), "gauge")
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "gauge"), "gauge")
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "claude"), "bars")  // no Claude logo in the public build
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "bars"), "bars")
        XCTAssertEqual(MenuBarMarkState.shapeName(saved: "none"), "none")
    }

    func testPaceStatesMap() {
        XCTAssertEqual(MenuBarMarkState(.behind), .behind)
        XCTAssertEqual(MenuBarMarkState(.onPace), .onPace)
        XCTAssertEqual(MenuBarMarkState(.ahead), .ahead)
        XCTAssertEqual(MenuBarMarkState(.farAhead), .farAhead)
    }
}
