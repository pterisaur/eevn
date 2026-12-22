import Foundation
import TaktiCore

/// Settings > General > "Command line and Claude Code": copies the `eevn` command that ships
/// inside Eevn.app (Contents/Helpers/eevn) to ~/.local/bin/eevn, links it into the first
/// folder on the default PATH that is writable without a password (Homebrew's, then
/// /usr/local/bin), and puts the Claude Code plugin (pace line, /pace, apply-days-off skill)
/// in ~/.local/share/eevn for Claude Code to add (PluginFolder moves the earlier one aside). Done by the app, not by a script in the
/// download, so it needs no second "Open Anyway". Nothing outside those paths is touched.
@MainActor
enum CommandInstall {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var helper: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(Brand.cliName)") }
    static var pluginSource: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/ClaudePlugin") }
    static var target: URL { home.appendingPathComponent(".local/bin/\(Brand.cliName)") }
    static var aliasTarget: URL { home.appendingPathComponent(".local/bin/\(Brand.aliasCLIName)") }
    static var plugin: PluginFolder { PluginFolder(home: home) }
    static var pluginTarget: URL { plugin.target }
    static let pathFolders = ["/opt/homebrew/bin", "/usr/local/bin"]

    static var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: target.path) }

    /// The commands to run in Claude Code after installing (shown in Settings and the guide).
    static var claudeCommands: [String] { plugin.commands }

    private static let ready = " The Claude Code plugin is ready in ~/.local/share/\(Brand.cliName)."
    private static func done(_ place: String, _ note: String) -> String { "Installed \(place).\(note)" }

    static func install() -> String {
        if Env.all["TAKTI_SMOKE"] == "1" { return done("~/.local/bin/\(Brand.cliName)", ready) } // a test run writes nothing
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: helper.path) else { return "This copy of \(Brand.name) has no command line tool inside it." }
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) || (try? fm.destinationOfSymbolicLink(atPath: target.path)) != nil {
                try fm.removeItem(at: target)
            }
            try fm.copyItem(at: helper, to: target)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            // The earlier name becomes a link to this copy, so scripts and status lines
            // written for it run the new command. It replaces the old copy this app installed.
            try? fm.removeItem(at: aliasTarget)
            try fm.createSymbolicLink(atPath: aliasTarget.path, withDestinationPath: Brand.cliName)
        } catch {
            return "Couldn\u{2019}t install the command: \(error.localizedDescription)"
        }
        var where_ = "~/.local/bin/\(Brand.cliName)"
        for d in pathFolders where fm.fileExists(atPath: d) && fm.isWritableFile(atPath: d) {
            let link = URL(fileURLWithPath: d).appendingPathComponent(Brand.cliName)
            let existing = try? fm.destinationOfSymbolicLink(atPath: link.path)
            if fm.fileExists(atPath: link.path) && existing == nil { break } // a real file there: leave it alone
            try? fm.removeItem(at: link)
            if (try? fm.createSymbolicLink(at: link, withDestinationURL: target)) != nil { where_ += ", linked from \(d)" }
            let alias = URL(fileURLWithPath: d).appendingPathComponent(Brand.aliasCLIName)
            if !fm.fileExists(atPath: alias.path) || (try? fm.destinationOfSymbolicLink(atPath: alias.path)) != nil {
                try? fm.removeItem(at: alias)
                try? fm.createSymbolicLink(at: alias, withDestinationURL: target)
            }
            break
        }
        var pluginNote = ""
        if fm.fileExists(atPath: pluginSource.path) {
            do {
                if fm.fileExists(atPath: pluginTarget.path) { try fm.removeItem(at: pluginTarget) }
                try fm.createDirectory(at: pluginTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: pluginSource, to: pluginTarget)
                pluginNote = ready
                _ = try? plugin.retireFormer()
            } catch {
                pluginNote = " The Claude Code plugin couldn\u{2019}t be copied: \(error.localizedDescription)"
            }
        }
        return done(where_, pluginNote)
    }
}
