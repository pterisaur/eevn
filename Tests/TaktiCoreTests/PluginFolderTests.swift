import XCTest
@testable import TaktiCore

/// The Claude Code plugin's folder and commands, and the move from its earlier name.
final class PluginFolderTests: XCTestCase {
    var home: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        home = fm.temporaryDirectory.appendingPathComponent("eevn-plugin-\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: home) }

    private func makeFormer() throws {
        let d = home.appendingPathComponent(".local/share/takti")
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        try "old".write(to: d.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
    }

    private func addMarketplace(_ path: String) throws {
        let d = home.appendingPathComponent(".claude/plugins")
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        let json: [String: Any] = ["x": ["source": ["source": "directory", "path": path]]]
        try JSONSerialization.data(withJSONObject: json).write(to: d.appendingPathComponent("known_marketplaces.json"))
    }

    func testCommandsUseTheCurrentNameOnly() {
        let p = PluginFolder(home: home)
        XCTAssertEqual(p.commands, ["/plugin marketplace add \(home.path)/.local/share/eevn", "/plugin install eevn@eevn"])
    }

    func testFormerFolderMovesToBackupsAndIsKept() throws {
        try makeFormer()
        try fm.createDirectory(at: PluginFolder(home: home).backups, withIntermediateDirectories: true)
        let to = try XCTUnwrap(PluginFolder(home: home).retireFormer())
        XCTAssertTrue(to.path.contains("/Backups/Apps/Eevn/"))
        XCTAssertTrue(fm.fileExists(atPath: to.appendingPathComponent("marker").path))
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent(".local/share/takti").path))
        // A second one in the same minute gets its own name.
        try makeFormer()
        XCTAssertNotEqual(try PluginFolder(home: home).retireFormer(), to)
        XCTAssertNil(try PluginFolder(home: home).retireFormer(), "nothing left to move")
    }

    func testFormerFolderStaysWhileClaudeCodeUsesIt() throws {
        try makeFormer()
        try addMarketplace(home.path + "/.local/share/takti")
        let p = PluginFolder(home: home)
        XCTAssertTrue(p.formerInUse)
        XCTAssertNil(try p.retireFormer())
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent(".local/share/takti").path))
        XCTAssertEqual(p.commands.prefix(2), ["/plugin uninstall takti@takti", "/plugin marketplace remove takti"])
        try addMarketplace(home.path + "/.local/share/eevn")
        XCTAssertFalse(p.formerInUse)
    }
}
