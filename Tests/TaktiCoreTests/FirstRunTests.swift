import XCTest
@testable import TaktiCore

/// The first-run notice names the real problem in plain words, one cause at a time.
final class FirstRunTests: XCTestCase {
    func testEachCauseGetsItsOwnNotice() {
        XCTAssertTrue(FirstRun.notice(lastError: nil, attempted: false).hasPrefix("Reading your Claude limit"))
        XCTAssertTrue(FirstRun.notice(lastError: "No Claude Code sign-in found in the keychain.", attempted: true).contains("isn\u{2019}t signed in"))
        XCTAssertTrue(FirstRun.notice(lastError: "The account reported no monthly spend cap (no extra_usage block).", attempted: true).contains("no weekly limit"))
        XCTAssertTrue(FirstRun.notice(lastError: "The Claude Code sign-in has expired. Use Claude Code once to refresh it.", attempted: true).contains("expired"))
        XCTAssertTrue(FirstRun.notice(lastError: "Sign-in unavailable: macOS wanted a password.", attempted: true).contains("macOS didn\u{2019}t let"))
        let other = FirstRun.notice(lastError: "Usage endpoint returned HTTP 500.", attempted: true)
        XCTAssertTrue(other.contains("HTTP 500"))
    }

    func testNoCapIsToldApartFromAFailedRequest() throws {
        for body in [#"{"five_hour":{}}"#, #"{"extra_usage":{"is_enabled":false}}"#] {
            XCTAssertThrowsError(try OAuthUsage.parse(Data(body.utf8), at: Date())) {
                XCTAssertTrue(FirstRun.noCap(String(describing: $0)))
                XCTAssertEqual(($0 as? FetchError)?.httpStatus, 200)
            }
        }
        XCTAssertFalse(FirstRun.noCap("Usage endpoint returned HTTP 500."))
        XCTAssertFalse(FirstRun.noCap(nil))
        var st = Engine(paths: Paths(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))).status(now: Date(), write: false)
        st.lastError = "The account's monthly spend cap is turned off."
        XCTAssertEqual(WidgetContent(status: st, chart: nil).headline, "No spend cap")
    }

    /// Eevn reads the account only: no other app's name or file is in any reading code or message.
    func testNoOtherAppIsRead() throws {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        for case let f as URL in FileManager.default.enumerator(at: src, includingPropertiesForKeys: nil)! where f.pathExtension == "swift" {
            for line in try String(contentsOf: f, encoding: .utf8).split(separator: "\n") {
                let l = line.trimmingCharacters(in: .whitespaces)
                guard !l.hasPrefix("//"), f.lastPathComponent != "GlyphSheet.swift" else { continue }
                XCTAssertFalse(l.lowercased().contains("codexbar") || l.lowercased().contains("tokentracker"), "\(f.lastPathComponent): \(l)")
            }
        }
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
