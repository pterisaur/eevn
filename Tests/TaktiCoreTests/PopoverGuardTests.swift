import XCTest
@testable import TaktiCore

/// The Today bar's time label, and the popover's no-border rule.
final class PopoverGuardTests: XCTestCase {
    func testTimeLabelCenteredAndClamped() {
        let w = 308.0
        // Mid-day: centered under the tick.
        let mid = TodayBarLayout.tickX(fraction: 0.5, width: w)
        XCTAssertEqual(TodayBarLayout.labelX(tickX: mid, width: w) + TodayBarLayout.labelWidth / 2, mid + 1, accuracy: 1e-9)
        // Start and end of the workday: the label stays inside the bar.
        let start = TodayBarLayout.tickX(fraction: 0, width: w)
        let end = TodayBarLayout.tickX(fraction: 1, width: w)
        XCTAssertEqual(start, 0)
        XCTAssertEqual(end, w - 2)
        XCTAssertEqual(TodayBarLayout.labelX(tickX: start, width: w), 0)
        XCTAssertEqual(TodayBarLayout.labelX(tickX: end, width: w), w - TodayBarLayout.labelWidth)
        XCTAssertEqual(TodayBarLayout.tickX(fraction: 1.4, width: w), w - 2)
    }

    /// Standing rule: the popover never has a border. Its root view (PopoverView's body, up to the
    /// headline section) and the MenuBarExtra that hosts it may not add a stroke, border or overlay.
    func testPopoverRootHasNoBorder() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let popover = try String(contentsOf: root.appendingPathComponent("Sources/TaktiApp/PopoverView.swift"), encoding: .utf8)
        let a = try XCTUnwrap(popover.range(of: "    var body: some View {"))
        let b = try XCTUnwrap(popover.range(of: "// MARK: Headline"))
        let body = String(popover[a.lowerBound..<b.lowerBound])
        for banned in [".overlay(", ".border(", "strokeBorder", ".stroke(", "shadow("] {
            XCTAssertFalse(body.contains(banned), "the popover root must not use \(banned)")
        }
        let app = try String(contentsOf: root.appendingPathComponent("Sources/TaktiApp/TaktiApp.swift"), encoding: .utf8)
        let m = try XCTUnwrap(app.range(of: "MenuBarExtra {"))
        let host = String(app[m.lowerBound...].prefix(400))
        for banned in [".overlay(", ".border(", "strokeBorder", ".stroke("] {
            XCTAssertFalse(host.contains(banned), "the MenuBarExtra must not add \(banned)")
        }
    }
}
