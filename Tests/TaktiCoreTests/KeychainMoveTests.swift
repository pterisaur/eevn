import Foundation
import XCTest
@testable import TaktiCore

final class KeychainMoveTests: XCTestCase {
    final class FakeOld: OldFeedItems, @unchecked Sendable {
        var items: [String: String]
        var denied: Set<String> = []
        var stuck: Set<String> = []
        var reads: [String] = []
        var markerSeenOnRead = false
        let marker: URL
        init(_ items: [String: String], marker: URL) { self.items = items; self.marker = marker }
        func ids() -> [String] { items.keys.sorted() }
        func readAllowingPrompt(_ id: String) -> String? {
            reads.append(id)
            markerSeenOnRead = FileManager.default.fileExists(atPath: marker.path)
            return denied.contains(id) ? nil : items[id]
        }
        func removeQuietly(_ id: String) -> Bool {
            if stuck.contains(id) { return false }
            items[id] = nil
            return true
        }
    }

    var paths: Paths!
    override func setUp() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("km-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        paths = Paths(root: dir)
    }

    func testMovesOnceAndRemovesTheOldItem() {
        let old = FakeOld(["f1": "https://example.com/a.ics"], marker: KeychainMove.markerURL(paths))
        let new = MemoryFeedSecrets()
        let m = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: new)
        XCTAssertEqual(m?.moved, ["f1"])
        XCTAssertEqual(new.address(for: "f1"), "https://example.com/a.ics")
        XCTAssertTrue(old.items.isEmpty)
        XCTAssertTrue(old.markerSeenOnRead, "the marker must exist before the read that can show a dialog")
        XCTAssertNil(KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: new), "never runs twice")
    }

    func testDenyNeverAsksAgain() {
        let old = FakeOld(["f1": "https://example.com/a.ics"], marker: KeychainMove.markerURL(paths))
        old.denied = ["f1"]
        let new = MemoryFeedSecrets()
        let m = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: new)
        XCTAssertEqual(m?.unreadable, ["f1"])
        XCTAssertNil(new.address(for: "f1"))
        XCTAssertEqual(old.items["f1"], "https://example.com/a.ics", "a refused item is kept, not deleted")
        _ = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: new)
        XCTAssertEqual(old.reads, ["f1"], "one read in total, so at most one dialog")
    }

    func testAMoveCutOffMidDialogIsTriedAgainUpToTheCap() throws {
        let url = KeychainMove.markerURL(paths)
        let old = FakeOld(["f1": "https://example.com/a.ics"], marker: url)
        // As left by a launch that quit while the dialog was up: started, never finished.
        try JSON.write(KeychainMoveMarker(startedAt: Date()), to: url)
        let m = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: MemoryFeedSecrets())
        XCTAssertEqual(m?.moved, ["f1"])
        XCTAssertEqual(m?.attempts, 2)

        var cut = KeychainMoveMarker(startedAt: Date())
        cut.attempts = KeychainMove.maxAttempts
        try JSON.write(cut, to: url)
        let old2 = FakeOld(["f2": "https://example.com/b.ics"], marker: url)
        XCTAssertNil(KeychainMove.run(paths: paths, feedIDs: ["f2"], from: old2, to: MemoryFeedSecrets()))
        XCTAssertEqual(old2.reads, [], "stops asking after the cap")
    }

    func testAnOldItemThatWontGoQuietlyIsLeft() {
        let old = FakeOld(["f1": "https://example.com/a.ics"], marker: KeychainMove.markerURL(paths))
        old.stuck = ["f1"]
        let m = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: MemoryFeedSecrets())
        XCTAssertEqual(m?.moved, ["f1"])
        XCTAssertEqual(m?.oldLeft, ["f1"])
    }

    func testAlreadyMovedAndRemovedCalendarsAskNothing() {
        let old = FakeOld(["f1": "https://example.com/a.ics", "gone": "https://example.com/b.ics"], marker: KeychainMove.markerURL(paths))
        let new = MemoryFeedSecrets()
        try? new.save("https://example.com/a.ics", for: "f1")
        let m = KeychainMove.run(paths: paths, feedIDs: ["f1"], from: old, to: new)
        XCTAssertEqual(old.reads, [], "no dialog when the new item already exists or the calendar was removed")
        XCTAssertEqual(m?.moved, [])
        XCTAssertTrue(old.items.isEmpty)
    }

    func testAddLineQuotesAndRefusesUnsafeAddresses() {
        let line = ToolFeedSecrets.addLine(service: "s", account: "A-1", address: "https://x.test/c.ics?k=1&t=2")
        XCTAssertEqual(line, "add-generic-password -U -s s -a \"A-1\" -l \"Eevn calendar address\" -w \"https://x.test/c.ics?k=1&t=2\"\n")
        XCTAssertNil(ToolFeedSecrets.addLine(service: "s", account: "a", address: "https://x.test/a b.ics"))
        XCTAssertNil(ToolFeedSecrets.addLine(service: "s", account: "a", address: "https://x.test/\"q"))
        XCTAssertNil(ToolFeedSecrets.addLine(service: "s", account: "a", address: ""))
    }
}
