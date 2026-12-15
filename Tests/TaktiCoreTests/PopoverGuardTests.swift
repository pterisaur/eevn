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
        // Takti's own panel: no border or stroke anywhere in it, and the comp's 12 pt corners.
        let panel = try String(contentsOf: root.appendingPathComponent("Sources/TaktiApp/StatusPanel.swift"), encoding: .utf8)
        for banned in ["borderColor", "strokeBorder", ".stroke(", ".border(", "hasShadow = true", ".titled"] {
            XCTAssertFalse(panel.contains(banned), "the panel must not use \(banned)")
        }
        XCTAssertTrue(panel.contains("l.cornerRadius = PanelChrome.cornerRadius"))
        XCTAssertTrue(panel.contains("l.borderWidth = PanelChrome.borderWidth"))
        XCTAssertEqual(PanelChrome.cornerRadius, 12)
        XCTAssertEqual(PanelChrome.borderWidth, 0)
    }

    // MARK: The panel's placement and open/close

    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)   // under a 25 pt menu bar
    let size = CGSize(width: 340, height: 469)

    func testPanelCenteredUnderTheIcon() {
        let icon = CGRect(x: 1000, y: 875, width: 60, height: 24)
        let c = PanelGeometry.contentFrame(anchor: icon, size: size, visible: visible)
        XCTAssertEqual(c.midX, icon.midX, accuracy: 1e-9)
        XCTAssertEqual(c.maxY, 875 - PanelChrome.gap, accuracy: 1e-9)
        XCTAssertEqual(c.size, size)
    }

    func testPanelNudgedInsideTheScreen() {
        let right = PanelGeometry.contentFrame(anchor: CGRect(x: 1410, y: 875, width: 30, height: 24), size: size, visible: visible)
        XCTAssertEqual(right.maxX, 1440 - PanelChrome.screenInset, accuracy: 1e-9)
        let left = PanelGeometry.contentFrame(anchor: CGRect(x: 0, y: 875, width: 30, height: 24), size: size, visible: visible)
        XCTAssertEqual(left.minX, PanelChrome.screenInset, accuracy: 1e-9)
        // A second display to the left, at negative x: the same rule on its own frame.
        let second = CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        let onSecond = PanelGeometry.contentFrame(anchor: CGRect(x: -100, y: 1055, width: 60, height: 24), size: size, visible: second)
        XCTAssertEqual(onSecond.maxX, -PanelChrome.screenInset, accuracy: 1e-9)
        XCTAssertEqual(onSecond.maxY, 1055 - PanelChrome.gap, accuracy: 1e-9)
        // A second display above the main one (y from 1080), item near its right edge: the
        // panel stays on that display, under its menu bar, inside its visible frame.
        let above = CGRect(x: 200, y: 1080, width: 2560, height: 1415)
        let onAbove = PanelGeometry.contentFrame(anchor: CGRect(x: 2700, y: 2495, width: 50, height: 24), size: size, visible: above)
        XCTAssertEqual(onAbove.maxY, 2495 - PanelChrome.gap, accuracy: 1e-9)
        XCTAssertEqual(onAbove.maxX, above.maxX - PanelChrome.screenInset, accuracy: 1e-9)
        XCTAssertTrue(above.contains(onAbove))
        // An item off the screen's top edge region (hidden): the panel opens at the visible top.
        let hidden = PanelGeometry.contentFrame(anchor: CGRect(x: 0, y: -11, width: 69, height: 22), size: size, visible: visible)
        XCTAssertEqual(hidden.maxY, 875 - PanelChrome.gap, accuracy: 1e-9)
        XCTAssertEqual(hidden.minX, PanelChrome.screenInset, accuracy: 1e-9)
    }

    func testWindowRoomForTheShadowAndResizeKeepsTheTop() {
        let c = CGRect(x: 100, y: 400, width: 340, height: 469)
        let w = PanelGeometry.windowFrame(content: c)
        XCTAssertEqual(w.width, 340 + 72)
        XCTAssertEqual(w.maxY, c.maxY + PanelChrome.marginTop, accuracy: 1e-9)
        XCTAssertEqual(PanelGeometry.contentInWindow(windowSize: w.size), CGRect(x: 36, y: 44, width: 340, height: 469))
        let taller = PanelGeometry.resized(w, height: w.height + 120)
        XCTAssertEqual(taller.maxY, w.maxY, accuracy: 1e-9)
        XCTAssertEqual(taller.minX, w.minX)
    }

    func testOpenCloseStates() {
        var s = PanelState.closed
        s = s.next(.iconClick); XCTAssertEqual(s, .open)
        s = s.next(.iconClick); XCTAssertEqual(s, .closed)
        for e in [PanelEvent.outsideClick, .escape, .otherMenuOpened, .spaceChanged, .screensChanged, .otherAppActivated] {
            XCTAssertEqual(PanelState.open.next(e), .closed)
            XCTAssertEqual(PanelState.closed.next(e), .closed)
        }
    }
}
