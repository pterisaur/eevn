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
    /// "max", "enterprise": the plan Claude Code saved beside the sign-in.
    public var subscription: String? = nil
    /// "default_claude_max_20x": which size of the plan.
    public var tier: String? = nil

    /// "Max 20x", "Pro", "Enterprise"; nil when the sign-in doesn't say.
    public var planName: String? {
        guard let s = subscription, !s.isEmpty else { return nil }
        let size = tier.flatMap { t in t.range(of: "[0-9]+x$", options: .regularExpression).map { String(t[$0]) } }
        return ([s.prefix(1).uppercased() + s.dropFirst()] + (size.map { [$0] } ?? [])).joined(separator: " ")
    }

    public static let keychainService = "Claude Code-credentials"

    public var isExpired: Bool { expiresAt.map { $0 <= Date() } ?? false }

    /// The keychain can hold more than one item under Claude Code's service name (an old
    /// sign-in is not always removed). Read them newest first and use the first one that
    /// has not expired; if all have expired, return the newest so the message is accurate.
    ///
    /// Eevn never reads Claude Code's item itself. Claude Code writes it with macOS's own
    /// `/usr/bin/security` tool, which makes that tool the item's trusted reader, and Claude Code
    /// rewrites it whenever it refreshes the sign-in, which drops any "Always Allow" another app
    /// was given. So Eevn asks `/usr/bin/security` for it (see SecurityTool). The item names and
    /// dates are listed with an attributes-only query, which never needs the password.
    public static let fileURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")

    public static func load(items: [Item]? = nil, file: URL = fileURL,
                            read: (String) -> SecurityTool.Result = { SecurityTool.readClaude(account: $0) }) throws -> ClaudeCredentials {
        var found: [ClaudeCredentials] = []
        var blocked = false
        for item in items ?? keychainItems() {
            switch read(item.account) {
            case .value(let data):
                if var c = parse(data) {
                    c.origin = "keychain \"\(keychainService)\" via /usr/bin/security, account \(item.account), saved \(stamp(item.modified))"
                    if !c.isExpired { return c }
                    found.append(c)
                }
            case .needsUser: blocked = true
            case .failed: break
            }
        }
        if let data = try? Data(contentsOf: file), var c = parse(data) {
            c.origin = "~/.claude/.credentials.json"
            if !c.isExpired { return c }
            found.append(c)
        }
        if let newest = found.max(by: { ($0.expiresAt ?? .distantPast) < ($1.expiresAt ?? .distantPast) }) { return newest }
        if blocked {
            throw FetchError("Sign-in unavailable: macOS wanted a password to read Claude Code's sign-in, so \(Brand.name) skipped it and asked nothing.")
        }
        throw FetchError("No Claude Code sign-in found in the keychain. Sign in to Claude Code on this Mac.")
    }

    public struct Item: Equatable, Sendable {
        public let account: String
        public let modified: Date?
        public init(account: String, modified: Date?) { self.account = account; self.modified = modified }
    }

    /// Names and dates only (no secrets, so no password prompt), newest first.
    public static func keychainItems() -> [Item] {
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

    static func stamp(_ d: Date?) -> String {
        guard let d else { return "unknown" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone.current
        f.dateFormat = "MMM d, h:mm a"
        return f.string(from: d)
    }

    static func parse(_ raw: Data) -> ClaudeCredentials? {
        let data = SecurityTool.unhex(raw) ?? raw
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let exp = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return ClaudeCredentials(accessToken: token, expiresAt: exp, subscription: oauth["subscriptionType"] as? String,
                                 tier: oauth["rateLimitTier"] as? String)
    }
}

/// The account's own cap numbers: GET api.anthropic.com/api/oauth/usage, the
/// `extra_usage` block (cents), read the way CodexBar (MIT) does, or a weekly plan's limit
/// (`seven_day`, percent only).
public enum OAuthUsage {
    public static func fetch(token: String, capFallbackDollars: Double, subscription: String? = nil, session: URLSession = .shared) async throws -> Reading {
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
        return try parse(data, at: Date(), capFallbackDollars: capFallbackDollars, subscription: subscription)
    }

    /// Plans whose own limit is the weekly one; their `extra_usage` is spend on top of it.
    static let weeklyPlans: Set<String> = ["max", "pro", "team"]

    /// The account's plan, from what it reports: a weekly limit is a non-null weekly percentage. An
    /// account that also reports a spend cap keeps the cap, unless its sign-in names a weekly plan.
    static func weekly(_ obj: [String: Any], at: Date, subscription: String?) -> Reading? {
        let extra = obj["extra_usage"] as? [String: Any]
        let spends = extra?["is_enabled"] as? Bool != false && ((num(extra?["monthly_limit"]) ?? 0) > 0 || num(extra?["used_credits"]) != nil)
        if spends, !weeklyPlans.contains(subscription?.lowercased() ?? "") { return nil }
        let limits = obj["limits"] as? [[String: Any]] ?? []
        let week = obj["seven_day"] as? [String: Any]
        let all = limits.first { $0["kind"] as? String == "weekly_all" }
        guard let used = num(week?["utilization_precise"]) ?? num(all?["percent_precise"]) ?? num(week?["utilization"]) ?? num(all?["percent"])
        else { return nil }
        var r = Reading(takenAt: at, usedDollars: max(0, used), limitDollars: 100, source: "oauth",
                        resetsAt: date(week?["resets_at"]) ?? date(all?["resets_at"]))
        r.plan = .weekly
        var d = WeeklyDetails()
        for row in (obj["seven_day_breakdown"] as? [String: Any])?["rows"] as? [[String: Any]] ?? [] {
            guard let n = row["display_name"] as? String, let p = num(row["percent_of_limit"]) else { continue }
            // "Other" only when there is some.
            if row["key"] as? String == "other", p <= 0 { continue }
            d.apps.append(.init(name: n, percent: p))
        }
        for l in limits where l["kind"] as? String == "weekly_scoped" {
            guard let m = (l["scope"] as? [String: Any])?["model"] as? [String: Any], let n = m["display_name"] as? String,
                  let p = num(l["percent_precise"]) ?? num(l["percent"]) else { continue }
            d.models.append(.init(name: n, percent: p))
        }
        d.fiveHourPercent = num((obj["five_hour"] as? [String: Any])?["utilization"])
        if let on = extra?["is_enabled"] as? Bool {
            d.extraUsage = .init(on: on, usedDollars: num(extra?["used_credits"]).map { $0 / 100 },
                                 limitDollars: num(extra?["monthly_limit"]).map { $0 / 100 })
        }
        r.weekly = d
        return r
    }

    /// Reset times come with fractions of a second that differ between readings: the nearest minute.
    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return nil }
        return Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60)
    }

    public static func parse(_ data: Data, at: Date, capFallbackDollars: Double? = nil, subscription: String? = nil) throws -> Reading {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FetchError("Usage response was not JSON.", httpStatus: 200)
        }
        if let w = weekly(obj, at: at, subscription: subscription) { return w }
        guard let extra = obj["extra_usage"] as? [String: Any] else {
            throw FetchError("The account reported no monthly spend cap (no extra_usage block).", httpStatus: 200)
        }
        if let enabled = extra["is_enabled"] as? Bool, !enabled {
            throw FetchError("The account's monthly spend cap is turned off.", httpStatus: 200)
        }
        guard let used = num(extra["used_credits"]) else {
            throw FetchError("The account reported a spend cap but no spend.", httpStatus: 200)
        }
        // Always cents, including Enterprise spend-only responses.
        if let limit = num(extra["monthly_limit"]), limit > 0 {
            return Reading(takenAt: at, usedDollars: used / 100, limitDollars: limit / 100, source: "oauth")
        }
        // Spend-only response: exact spend, limit from the cap setting.
        guard let cap = capFallbackDollars else {
            throw FetchError("The account reported spend but no dollar limit.", httpStatus: 200)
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
