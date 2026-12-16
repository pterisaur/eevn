import Foundation
import XCTest
@testable import TaktiCore

/// Who may read the keychain, and how: the app reads Claude Code's item only through
/// /usr/bin/security, never asks for a password, and the command line never touches it.
final class KeychainAccessTests: XCTestCase {
    let fixture = Data(#"{"claudeAiOauth":{"accessToken":"fixture-token","expiresAt":4102444800000}}"#.utf8)
    /// Never the real ~/.claude/.credentials.json.
    let none = URL(fileURLWithPath: "/nonexistent/takti-test/credentials.json")
    let expired = Data(#"{"claudeAiOauth":{"accessToken":"old-token","expiresAt":1000}}"#.utf8)

    func testReadArgumentsCarryNoSecret() {
        let a = SecurityTool.readArguments(account: "someone")
        XCTAssertEqual(a, ["find-generic-password", "-s", "Claude Code-credentials", "-a", "someone", "-w"])
        XCTAssertEqual(SecurityTool.path, "/usr/bin/security")
    }

    /// The real tool, on an item that does not exist (nothing secret is read).
    func testRunnerReportsAMissingItem() {
        XCTAssertEqual(SecurityTool.run(["find-generic-password", "-s", "takti-test-no-such-item-\(UUID().uuidString)", "-w"], timeout: 5), .failed)
    }

    func testInterpretExitStatus() {
        XCTAssertEqual(SecurityTool.interpret(status: 0, stdout: Data("abc\n".utf8)), .value(Data("abc".utf8)))
        XCTAssertEqual(SecurityTool.interpret(status: 0, stdout: Data()), .failed)
        XCTAssertEqual(SecurityTool.interpret(status: 44, stdout: Data()), .failed)
        XCTAssertEqual(SecurityTool.interpret(status: 51, stdout: Data()), .needsUser)
        XCTAssertEqual(SecurityTool.interpret(status: 128, stdout: Data()), .needsUser)
    }

    func testHexOutputIsDecoded() {
        let hex = Data(fixture.map { String(format: "%02x", $0) }.joined().utf8)
        XCTAssertEqual(SecurityTool.unhex(hex), fixture)
        XCTAssertNil(SecurityTool.unhex(fixture))
        XCTAssertEqual(ClaudeCredentials.parse(hex)?.accessToken, "fixture-token")
    }

    func testLoadUsesNewestUnexpiredItem() throws {
        let items = [ClaudeCredentials.Item(account: "new", modified: Date()), ClaudeCredentials.Item(account: "old", modified: .distantPast)]
        var asked: [String] = []
        let c = try ClaudeCredentials.load(items: items, file: none) { acct in
            asked.append(acct)
            return acct == "new" ? .value(self.expired) : .value(self.fixture)
        }
        XCTAssertEqual(c.accessToken, "fixture-token")
        XCTAssertEqual(asked, ["new", "old"])
        XCTAssertTrue(c.origin.contains("/usr/bin/security"))
        XCTAssertFalse(c.origin.contains("fixture-token"))
    }

    func testNeedsUserFailsQuietlyWithSignInUnavailable() {
        let items = [ClaudeCredentials.Item(account: "a", modified: Date())]
        XCTAssertThrowsError(try ClaudeCredentials.load(items: items, file: none) { _ in .needsUser }) { e in
            let m = String(describing: e)
            XCTAssertTrue(m.hasPrefix("Sign-in unavailable"), m)
        }
    }

    func testCommandLineHasNoKeychainStore() throws {
        let paths = Paths(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        if Env.all["TAKTI_SMOKE"] == nil {
            XCTAssertTrue(FeedSecrets.forCommandLine(paths: paths) is NoFeedSecrets)
            XCTAssertFalse(FeedSecrets.commandLineSyncsItself)
        }
        XCTAssertThrowsError(try NoFeedSecrets().save("https://example.com/a.ics", for: "x"))
        XCTAssertNil(NoFeedSecrets().address(for: "x"))
    }

    /// Source guards: no keychain call anywhere in the command line tool, and no direct
    /// Security.framework read of Claude Code's item anywhere.
    func testSourcesKeepKeychainOutOfTheCommandLine() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cli = try String(contentsOf: root.appendingPathComponent("Sources/takti/main.swift"), encoding: .utf8)
        for banned in ["SecItem", "KeychainFeedSecrets", "ClaudeCredentials", "UsageFetcher", "SecurityTool", "kSecClass"] {
            XCTAssertFalse(cli.contains(banned), "the command line must not use \(banned)")
        }
        let src = try String(contentsOf: root.appendingPathComponent("Sources/TaktiCore/Sources.swift"), encoding: .utf8)
        XCTAssertFalse(src.contains("kSecReturnData"), "Claude Code's secret is read only through /usr/bin/security")
    }
}
