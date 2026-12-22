import XCTest
@testable import TaktiCore

/// The auto re-pace caption's time: short enough to fit the popover's 308 pt line.
final class AutoRepaceCaptionTests: XCTestCase {
    func testShortHourDropsZeroMinutesOnly() {
        XCTAssertEqual(Fmt.shortHour(17), "5 PM")
        XCTAssertEqual(Fmt.shortHour(12.5), "12:30 PM")
        XCTAssertEqual(Fmt.shortHour(9), "9 AM")
        XCTAssertEqual(Fmt.hour(17), "5:00 PM", "the full form is unchanged everywhere else")
    }
}
