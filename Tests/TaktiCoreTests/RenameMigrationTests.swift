import XCTest
@testable import TaktiCore

/// The move from Hiljaa to Takti: the data folder is copied once (the original stays), and
/// feed addresses are copied once from the old secret store to the new one.
final class RenameMigrationTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("takti-rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testHiljaaFolderIsCopiedOnceAndKept() throws {
        let fm = FileManager.default
        let support = dir.appendingPathComponent("Library/Application Support")
        let old = support.appendingPathComponent("Hiljaa")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try #"{"capFallbackDollars":900}"#.write(to: old.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
        // An older folder is ignored when Hiljaa's exists.
        try fm.createDirectory(at: support.appendingPathComponent("Lunte"), withIntermediateDirectories: true)
        let root = support.appendingPathComponent("Takti")

        XCTAssertEqual(Paths.migrate(support: support, to: root)?.lastPathComponent, "Hiljaa")
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("settings.json").path))
        XCTAssertTrue(fm.fileExists(atPath: old.appendingPathComponent("settings.json").path), "the old folder stays as a backup")
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("Lunte").path))
        let marker = try XCTUnwrap(JSON.read(RenameMarker.self, from: Paths(root: root).migrated))
        XCTAssertEqual(marker.from, "Hiljaa")
        XCTAssertNil(marker.feedsCopiedAt)

        // A change in Takti's folder is never overwritten by a second run.
        try "{}".write(to: root.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
        XCTAssertNil(Paths.migrate(support: support, to: root))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("settings.json"), encoding: .utf8), "{}")
    }

    func testFeedAddressesAreCopiedOnceAndNothingIsRemoved() throws {
        let support = dir.appendingPathComponent("support")
        let old = support.appendingPathComponent("Hiljaa")
        let oldStore = FeedStore(paths: Paths(root: old), secrets: MemoryFeedSecrets())
        oldStore.save([CalendarFeed(id: "a", name: "Work", role: .daysOff), CalendarFeed(id: "b", name: "Holidays", role: .holidays),
                       CalendarFeed(id: "c", name: "Gone", role: .daysOff)])
        let root = support.appendingPathComponent("Takti")
        XCTAssertNotNil(Paths.migrate(support: support, to: root))
        let paths = Paths(root: root)

        let former = MemoryFeedSecrets()
        try former.save("https://example.test/a.ics", for: "a")
        try former.save("https://example.test/b.ics", for: "b")
        let current = MemoryFeedSecrets()
        try current.save("https://example.test/b-new.ics", for: "b")

        XCTAssertEqual(FormerFeeds.copy(paths: paths, from: former, to: current), 1)
        XCTAssertEqual(current.address(for: "a"), "https://example.test/a.ics")
        XCTAssertEqual(current.address(for: "b"), "https://example.test/b-new.ics", "an address already in Takti's store wins")
        XCTAssertNil(current.address(for: "c"))
        XCTAssertEqual(former.address(for: "a"), "https://example.test/a.ics", "the old item stays")
        let marker = try XCTUnwrap(JSON.read(RenameMarker.self, from: paths.migrated))
        XCTAssertEqual(marker.feedsCopied, 1)
        XCTAssertEqual(marker.feedsMissing, ["c"])

        // Runs once.
        current.remove("a")
        XCTAssertNil(FormerFeeds.copy(paths: paths, from: former, to: current))
        XCTAssertNil(current.address(for: "a"))
    }

    func testNoMarkerMeansNoFeedCopy() {
        let paths = Paths(root: dir.appendingPathComponent("Takti"))
        XCTAssertNil(FormerFeeds.copy(paths: paths, from: MemoryFeedSecrets(), to: MemoryFeedSecrets()))
    }

    func testHiljaaVariablesAreReadAsTakti() {
        setenv("HILJAA_RENAME_PROBE", "old", 1)
        defer { unsetenv("HILJAA_RENAME_PROBE"); unsetenv("TAKTI_RENAME_PROBE") }
        XCTAssertEqual(Env.all["TAKTI_RENAME_PROBE"], "old")
        setenv("TAKTI_RENAME_PROBE", "new", 1)
        XCTAssertEqual(Env.all["TAKTI_RENAME_PROBE"], "new")
    }
}
