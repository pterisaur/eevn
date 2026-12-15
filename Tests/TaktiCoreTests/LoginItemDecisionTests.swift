import XCTest
@testable import TaktiCore

/// Open at login: the app registers whenever the setting is on and macOS does not already
/// hold the item, so a notFound right after install is retried instead of kept.
final class LoginItemDecisionTests: XCTestCase {
    typealias S = LoginItemState

    func testOnRegistersUnlessHeld() {
        XCTAssertEqual(S.action(want: true, status: S.notFound), .register)
        XCTAssertEqual(S.action(want: true, status: S.notRegistered), .register)
        XCTAssertEqual(S.action(want: true, status: "unknown"), .register)
        XCTAssertEqual(S.action(want: true, status: S.enabled), .none)
        XCTAssertEqual(S.action(want: true, status: S.requiresApproval), .none)
    }

    func testOffUnregistersOnlyWhatMacOSHolds() {
        XCTAssertEqual(S.action(want: false, status: S.enabled), .unregister)
        XCTAssertEqual(S.action(want: false, status: S.requiresApproval), .unregister)
        XCTAssertEqual(S.action(want: false, status: S.notFound), .none)
        XCTAssertEqual(S.action(want: false, status: S.notRegistered), .none)
    }

    func testUnsetLeavesMacOSAlone() {
        for s in [S.enabled, S.requiresApproval, S.notRegistered, S.notFound] {
            XCTAssertEqual(S.action(want: nil, status: s), .none)
        }
    }
}
