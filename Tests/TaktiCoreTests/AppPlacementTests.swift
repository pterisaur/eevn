import XCTest
import CoreGraphics
@testable import TaktiCore

final class AppPlacementTests: XCTestCase {
    func testApplicationsFolders() {
        let home = "/Users/someone"
        XCTAssertTrue(AppPlacement.isInApplications("/Applications/Eevn.app", home: home))
        XCTAssertTrue(AppPlacement.isInApplications("/Applications/Utilities/Eevn.app", home: home))
        XCTAssertTrue(AppPlacement.isInApplications("/Users/someone/Applications/Eevn.app", home: home))
        XCTAssertFalse(AppPlacement.isInApplications("/Users/someone/Downloads/Eevn/Eevn.app", home: home))
        XCTAssertFalse(AppPlacement.isInApplications("/private/var/folders/x/T/AppTranslocation/1/d/Eevn.app", home: home))
        XCTAssertFalse(AppPlacement.isInApplications("/ApplicationsOld/Eevn.app", home: home))
    }

    let laptop = AppPlacement.Screen(frame: CGRect(x: 0, y: 0, width: 1470, height: 956), notch: 662...808)

    func testVisibleIcon() {
        let f = CGRect(x: 1100, y: 932, width: 60, height: 24)
        XCTAssertFalse(AppPlacement.iconIsHidden(visible: true, frame: f, screens: [laptop]))
    }

    func testHiddenIcons() {
        XCTAssertTrue(AppPlacement.iconIsHidden(visible: false, frame: CGRect(x: 1100, y: 932, width: 60, height: 24), screens: [laptop]))
        XCTAssertTrue(AppPlacement.iconIsHidden(visible: true, frame: nil, screens: [laptop]))
        XCTAssertTrue(AppPlacement.iconIsHidden(visible: true, frame: .zero, screens: [laptop]))
        // Pushed off screen by a menu bar manager's hidden section.
        XCTAssertTrue(AppPlacement.iconIsHidden(visible: true, frame: CGRect(x: -400, y: 932, width: 60, height: 24), screens: [laptop]))
        // Behind the notch.
        XCTAssertTrue(AppPlacement.iconIsHidden(visible: true, frame: CGRect(x: 700, y: 932, width: 60, height: 24), screens: [laptop]))
    }

    func testSecondScreenWithoutNotch() {
        let ext = AppPlacement.Screen(frame: CGRect(x: 1470, y: 0, width: 1920, height: 1080))
        let f = CGRect(x: 2200, y: 1056, width: 60, height: 24)
        XCTAssertFalse(AppPlacement.iconIsHidden(visible: true, frame: f, screens: [laptop, ext]))
    }
}
