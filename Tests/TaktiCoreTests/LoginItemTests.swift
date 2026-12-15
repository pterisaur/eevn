import XCTest
@testable import TaktiCore

/// `takti settings get open-at-login` prints the request and what macOS last reported.
final class LoginItemTests: XCTestCase {
    func state(_ s: String) -> LoginItemState { LoginItemState(status: s, at: Date(timeIntervalSince1970: 0)) }

    func testRequestWithEachMacOSStatus() {
        XCTAssertEqual(SettingsControl.openAtLoginText(request: true, macOS: state("enabled")), "on (macOS: enabled)")
        XCTAssertEqual(SettingsControl.openAtLoginText(request: false, macOS: state("notRegistered")), "off (macOS: notRegistered)")
        XCTAssertEqual(SettingsControl.openAtLoginText(request: true, macOS: state("notFound")), "on (macOS: notFound)")
        XCTAssertEqual(SettingsControl.openAtLoginText(request: true, macOS: state("requiresApproval")),
                       "on (macOS: requiresApproval; approve it in System Settings > General > Login Items)")
    }

    func testNoRequestOrNoReport() {
        XCTAssertEqual(SettingsControl.openAtLoginText(request: nil, macOS: state("enabled")),
                       "not set here (the app's own setting stands) (macOS: enabled)")
        XCTAssertEqual(SettingsControl.openAtLoginText(request: true, macOS: nil),
                       "on (macOS: not reported yet; open the app to apply it)")
    }

    func testCommandLineReadsTheAppsReport() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let engine = Engine(paths: Paths(root: home))
        let store = SettingsStore(paths: engine.paths)
        try SettingsControl.set("open-at-login", "on", store: store, source: "test", engine.settingsContext())
        engine.saveLoginItem(state(LoginItemState.requiresApproval))
        let shown = SettingsControl.key("open-at-login")!.get(store.load(), engine.settingsContext())
        XCTAssertEqual(shown, "on (macOS: requiresApproval; approve it in System Settings > General > Login Items)")
        XCTAssertTrue(engine.loginItem()!.needsApproval)
        engine.saveLoginItem(state(LoginItemState.enabled))
        XCTAssertEqual(SettingsControl.key("open-at-login")!.get(store.load(), engine.settingsContext()), "on (macOS: enabled)")
    }
}
