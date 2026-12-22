import Foundation

/// Where the Claude Code plugin is installed, and the move from its earlier folder and name.
/// Paths hang off `home`, so tests run against a temporary one.
public struct PluginFolder: Sendable {
    public let home: URL
    public init(home: URL) { self.home = home }

    public var target: URL { home.appendingPathComponent(".local/share/\(Brand.cliName)") }
    var former: URL { home.appendingPathComponent(".local/share/\(Brand.aliasCLIName)") }
    var backups: URL { home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Backups/Apps") }
    var marketplaces: URL { home.appendingPathComponent(".claude/plugins/known_marketplaces.json") }

    /// Claude Code still loads the plugin from the earlier folder, so that folder has to stay.
    public var formerInUse: Bool {
        guard let s = try? String(contentsOf: marketplaces, encoding: .utf8) else { return false }
        return s.replacingOccurrences(of: "\\/", with: "/").contains(".local/share/\(Brand.aliasCLIName)\"")
    }

    /// The commands to run in Claude Code, one at a time. Someone who added the plugin under
    /// its earlier name removes that one first.
    public var commands: [String] {
        let old = Brand.aliasCLIName, new = Brand.cliName
        return (formerInUse ? ["/plugin uninstall \(old)@\(old)", "/plugin marketplace remove \(old)"] : [])
            + ["/plugin marketplace add \(target.path)", "/plugin install \(new)@\(new)"]
    }

    /// Takes the earlier folder out of the way, never deleting it: into iCloud Drive's
    /// Backups/Apps when this Mac has that folder, otherwise to the Trash. Left alone while
    /// Claude Code still uses it. Returns where it went.
    @discardableResult
    public func retireFormer(now: Date = Clock.now()) throws -> URL? {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: former.path, isDirectory: &isFolder), isFolder.boolValue, !formerInUse else { return nil }
        guard fm.fileExists(atPath: backups.path) else {
            var trashed: NSURL?
            try fm.trashItem(at: former, resultingItemURL: &trashed)
            return trashed as URL?
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy.MM.dd HHmm"
        let parent = backups.appendingPathComponent(Brand.name)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let base = "\(f.string(from: now)) Claude Code plugin"
        var to = parent.appendingPathComponent(base), n = 2
        while fm.fileExists(atPath: to.path) { to = parent.appendingPathComponent("\(base) \(n)"); n += 1 }
        try fm.moveItem(at: former, to: to)
        return to
    }
}
