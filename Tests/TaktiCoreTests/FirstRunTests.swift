import XCTest
@testable import TaktiCore

/// The first-run notice names the real problem in plain words, never the fallback list.
final class FirstRunTests: XCTestCase {
    let fb = " Fallback: No TokenTracker cache file. Fallback: No CodexBar snapshot file."

    func testEachCauseGetsItsOwnNotice() {
        XCTAssertTrue(FirstRun.notice(lastError: nil, attempted: false).hasPrefix("Reading your monthly cap"))
        XCTAssertTrue(FirstRun.notice(lastError: "No Claude Code sign-in found in the keychain." + fb, attempted: true).contains("isn\u{2019}t signed in"))
        XCTAssertTrue(FirstRun.notice(lastError: "The account reported no monthly spend cap (no extra_usage block)." + fb, attempted: true).contains("Enterprise"))
        XCTAssertTrue(FirstRun.notice(lastError: "The Claude Code sign-in has expired. Use Claude Code once to refresh it." + fb, attempted: true).contains("expired"))
        XCTAssertTrue(FirstRun.notice(lastError: "Sign-in unavailable: macOS wanted a password." + fb, attempted: true).contains("macOS didn\u{2019}t let"))
        let other = FirstRun.notice(lastError: "Usage endpoint returned HTTP 500." + fb, attempted: true)
        XCTAssertTrue(other.contains("HTTP 500"))
        XCTAssertFalse(other.contains("Fallback"))
    }

    func testDefaultsCarryNothingPersonal() {
        let s = Settings()
        XCTAssertNil(s.noWorkDaysFile)
        XCTAssertNil(s.timeZoneID)
        XCTAssertEqual(s.timeZone, TimeZone.current)
        XCTAssertEqual(s.capFallbackDollars, 1000)
        XCTAssertFalse(s.autoRepace)
        XCTAssertNil(s.daysOffCalendarIDs)
        XCTAssertNil(s.holidayCalendarID)
        XCTAssertTrue(s.dayOffLabels.isEmpty)
    }
}
