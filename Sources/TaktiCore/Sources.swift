import Foundation
import Security

public struct FetchError: Error, CustomStringConvertible {
    public let description: String
    public var httpStatus: Int? = nil
    public init(_ d: String, httpStatus: Int? = nil) { description = d; self.httpStatus = httpStatus }
}

/// The Claude Code sign-in, read from the login keychain (or ~/.claude/.credentials.json).
/// The token stays in memory only; it is never written or logged.
public struct ClaudeCredentials: Sendable {
    public let accessToken: String
    public let expiresAt: Date?
    /// Where it came from, for the diagnostics line (item name, account, saved time). Never the token.
    public var origin: String = ""

    public static let keychainService = "Claude Code-credentials"

    public var isExpired: Bool { expiresAt.map { $0 <= Date() } ?? false }

    /// The keychain can hold more than one item under Claude Code's service name (an old
    /// sign-in is not always removed). Read them newest first and use the first one that
    /// has not expired; if all have expired, return the newest so the message is accurate.
    public static func load() throws -> ClaudeCredentials {
        var found: [ClaudeCredentials] = []
        for item in keychainItems() {
            if let data = keychainData(account: item.account), var c = parse(data) {
                c.origin = "keychain \"\(keychainService)\", account \(item.account), saved \(stamp(item.modified))"
                if !c.isExpired { return c }
                found.append(c)
            }
        }
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
        if let data = try? Data(contentsOf: file), var c = parse(data) {
            c.origin = "~/.claude/.credentials.json"
            if !c.isExpired { return c }
            found.append(c)
        }
        if let newest = found.max(by: { ($0.expiresAt ?? .distantPast) < ($1.expiresAt ?? .distantPast) }) { return newest }
        throw FetchError("No Claude Code sign-in found in the keychain. Sign in to Claude Code on this Mac, then allow \(Brand.name) to read it.")
    }

    struct Item { let account: String; let modified: Date? }

    /// Names and dates only (no secrets), newest first.
    static func keychainItems() -> [Item] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let rows = out as? [[String: Any]] else { return [] }
        return rows.map { Item(account: $0[kSecAttrAccount as String] as? String ?? "",
                               modified: $0[kSecAttrModificationDate as String] as? Date) }
            .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }

    static func keychainData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func stamp(_ d: Date?) -> String {
        guard let d else { return "unknown" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone.current
        f.dateFormat = "MMM d, h:mm a"
        return f.string(from: d)
    }

    static func parse(_ data: Data) -> ClaudeCredentials? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let exp = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return ClaudeCredentials(accessToken: token, expiresAt: exp)
    }
}

/// The account's own cap numbers: GET api.anthropic.com/api/oauth/usage, the
/// `extra_usage` block (cents), as CodexBar's ClaudeOAuthUsageFetcher reads it.
public enum OAuthUsage {
    public static func fetch(token: String, capFallbackDollars: Double, session: URLSession = .shared) async throws -> Reading {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("claude-cli/2.1.0 (external, cli)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: break
        case 401: throw FetchError("The Claude Code sign-in was refused (401). Open Claude Code once to refresh it.", httpStatus: 401)
        case 429: throw FetchError("Rate limited by the usage endpoint (429); will retry.", httpStatus: 429)
        default: throw FetchError("Usage endpoint returned HTTP \(code).", httpStatus: code)
        }
        return try parse(data, at: Date(), capFallbackDollars: capFallbackDollars)
    }

    public static func parse(_ data: Data, at: Date, capFallbackDollars: Double? = nil) throws -> Reading {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FetchError("Usage response was not JSON.")
        }
        guard let extra = obj["extra_usage"] as? [String: Any] else {
            throw FetchError("The account reported no monthly spend cap (no extra_usage block).")
        }
        if let enabled = extra["is_enabled"] as? Bool, !enabled {
            throw FetchError("The account's monthly spend cap is turned off.")
        }
        guard let used = num(extra["used_credits"]) else {
            throw FetchError("The account reported a spend cap but no spend.")
        }
        // Always cents, including Enterprise spend-only responses (CodexBar).
        if let limit = num(extra["monthly_limit"]), limit > 0 {
            return Reading(takenAt: at, usedDollars: used / 100, limitDollars: limit / 100, source: "oauth")
        }
        // Spend-only response: exact spend, limit from the cap setting.
        guard let cap = capFallbackDollars else {
            throw FetchError("The account reported spend but no dollar limit.")
        }
        var r = Reading(takenAt: at, usedDollars: used / 100, limitDollars: cap, source: "oauth")
        r.note = "The account gave spend but no limit; the limit is the cap setting (\(cap))."
        return r
    }

    static func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }
}

/// Fallback: CodexBar's widget snapshot keeps the cap's percentage (not dollars).
public enum CodexBarSnapshot {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/Y5PE65HELJ.com.steipete.codexbar/widget-snapshot.json")
    }

    /// A monthly cap moves slowly, so a snapshot up to 36h old still counts (same as extract.mjs).
    public static func read(url: URL = defaultURL, capDollars: Double, now: Date = Date()) throws -> Reading {
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            let ns = error as NSError
            if ns.code == NSFileReadNoSuchFileError { throw FetchError("No CodexBar snapshot file.") }
            throw FetchError("Can't open CodexBar's snapshot (macOS may be blocking access to another app's data: \(ns.localizedDescription)).")
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = obj["entries"] as? [[String: Any]],
              let claude = entries.first(where: { $0["provider"] as? String == "claude" }),
              let rows = claude["usageRows"] as? [[String: Any]],
              let row = rows.first(where: { $0["id"] as? String == "extraUsage" || $0["title"] as? String == "Monthly cap" }),
              let window = row["window"] as? [String: Any],
              let pct = OAuthUsage.num(window["usedPercent"]),
              let updatedStr = claude["updatedAt"] as? String,
              let updated = ISO8601DateFormatter().date(from: updatedStr)
        else { throw FetchError("No CodexBar snapshot with a monthly cap.") }
        guard now.timeIntervalSince(updated) < 36 * 3600 else {
            throw FetchError("CodexBar's snapshot is more than 36 hours old.")
        }
        let resets = (window["resetsAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return Reading(takenAt: updated, usedDollars: pct / 100 * capDollars, limitDollars: capDollars,
                       source: "snapshot", resetsAt: resets)
    }
}

/// Today's Claude Code spend from local logs, via `CodexBarCLI cost` (no keychain needed).
public enum LocalCost {
    public static let cliPath = "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI"

    public static func today(date: String) -> LocalToday? {
        guard FileManager.default.isExecutableFile(atPath: cliPath) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cliPath)
        p.arguments = ["cost", "--provider", "claude", "--json"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parse(data, date: date)
    }

    public static func parse(_ data: Data, date: String) -> LocalToday? {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let claude = arr.first(where: { $0["provider"] as? String == "claude" }) ?? arr.first,
              let daily = claude["daily"] as? [[String: Any]] else { return nil }
        let cost = daily.first(where: { $0["date"] as? String == date }).flatMap { OAuthUsage.num($0["totalCost"]) } ?? 0
        return LocalToday(date: date, dollars: cost, at: Date())
    }
}
