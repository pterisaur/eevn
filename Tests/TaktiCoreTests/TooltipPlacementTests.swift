import CoreGraphics
import XCTest
@testable import TaktiCore

final class TooltipPlacementTests: XCTestCase {
    let size = CGSize(width: 120, height: 22)
    let bounds = CGRect(x: 0, y: -28, width: 300, height: 84)

    func rect(_ c: CGPoint) -> CGRect {
        CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
    }

    func testAboveTheBarWhenThereIsRoom() {
        let c = TooltipPlacement.center(anchorX: 150, anchorTop: 30, size: size, bounds: bounds)
        XCTAssertEqual(c.x, 150)
        XCTAssertEqual(rect(c).maxY, 26, accuracy: 1e-9)
    }

    func testFlipsBelowWhenTheTopHasNoRoom() {
        let tight = CGRect(x: 0, y: 0, width: 300, height: 220)
        let c = TooltipPlacement.center(anchorX: 150, anchorTop: 10, size: size, bounds: tight)
        XCTAssertEqual(rect(c).minY, 14, accuracy: 1e-9)
        XCTAssertTrue(tight.contains(rect(c)))
    }

    func testShiftsInsideAtTheLeftAndRightEdges() {
        let left = TooltipPlacement.center(anchorX: 4, anchorTop: 30, size: size, bounds: bounds)
        let right = TooltipPlacement.center(anchorX: 298, anchorTop: 30, size: size, bounds: bounds)
        XCTAssertEqual(rect(left).minX, 0, accuracy: 1e-9)
        XCTAssertEqual(rect(right).maxX, 300, accuracy: 1e-9)
    }

    func testNeverLeavesTheBoundsAnywhere() {
        let small = CGRect(x: 0, y: 0, width: 300, height: 30)
        for x in stride(from: -20.0, through: 320, by: 7) {
            for top in stride(from: -40.0, through: 80, by: 3) {
                for b in [bounds, small] {
                    let r = rect(TooltipPlacement.center(anchorX: x, anchorTop: top, size: size, bounds: b))
                    XCTAssertTrue(b.insetBy(dx: -1e-9, dy: -1e-9).contains(r), "x \(x) top \(top) \(b)")
                }
            }
        }
    }
}
