import Foundation
import LocalAuthentication
import PaceCore
import Security

/// A calendar added by its iCal (ICS) address, for example a Google Calendar's
/// "Secret address in iCal format". The address itself is never stored here: it lives in
/// a keychain item saved through macOS's keychain tool (`ToolFeedSecrets`, account = feed id).
public struct CalendarFeed: Codable, Equatable, Sendable, Identifiable {
    public enum Role: String, Codable, Sendable {
        /// Read for days off: events titled with one of the keywords.
        case daysOff
        /// Read for public holidays: every all-day event is a holiday.
        case holidays
    }

    public var id: String
    public var name: String
    public var role: Role
    /// Days-off feeds can be switched off without removing them.
    public var enabled: Bool = true
    public var lastSyncAt: Date?
    /// The last sync's error in plain words, never containing the address.
    public var lastError: String?
    public var lastAttemptAt: Date?
    /// Date -> event titles from the last good sync (days off: matching events only;
    /// holidays: every all-day event).
    public var days: [String: [String]] = [:]
    /// Recurring events whose rule could not be expanded at the last sync.
    public var unsupportedRules: Int = 0

    public init(id: String = UUID().uuidString, name: String, role: Role) {
        self.id = id
        self.name = name
        self.role = role
    }

    public static let syncEvery: TimeInterval = 6 * 3600

    public func due(now: Date) -> Bool {
        guard let t = lastAttemptAt else { return true }
        return now.timeIntervalSince(t) >= Self.syncEvery
    }
}

/// Where a feed's address is kept. The app uses the keychain; tests and smoke runs use memory.
public protocol FeedSecretStore: Sendable {
    func address(for id: String) -> String?
    func save(_ address: String, for id: String) throws
    func remove(_ id: String)
    /// Why an address could not be read, when it exists but reading it was refused.
    func readProblem(for id: String) -> String?
}

extension FeedSecretStore {
    public func readProblem(for id: String) -> String? { nil }
}

public final class MemoryFeedSecrets: FeedSecretStore, @unchecked Sendable {
    private var items: [String: String] = [:]
    private let lock = NSLock()
    public init() {}
    public func address(for id: String) -> String? { lock.withLock { items[id] } }
    public func save(_ address: String, for id: String) throws { lock.withLock { items[id] = address } }
    public func remove(_ id: String) { lock.withLock { _ = items.removeValue(forKey: id) } }
}

/// Eevn's own generic-password items: one per feed, service "com.pterisaur.takti.feeds".
public struct KeychainFeedSecrets: FeedSecretStore {
    public static let service = "com.pterisaur.takti.feeds"
    /// Where Hiljaa kept the same items; read once when the data folder came from Hiljaa.
    public static let formerService = "com.pterisaur.hiljaa.feeds"
    public let service: String
    public init(service: String = KeychainFeedSecrets.service) { self.service = service }

    /// Reads never show a password dialog: a read that would need one fails, and the feed
    /// shows readProblem instead. Eevn made these items, so it is their trusted reader.
    public func address(for id: String) -> String? {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        NoPrompt.apply(&q)
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public func readProblem(for id: String) -> String? {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        NoPrompt.apply(&q)
        var out: AnyObject?
        let s = SecItemCopyMatching(q as CFDictionary, &out)
        if s == errSecSuccess || s == errSecItemNotFound { return nil }
        return "Eevn wasn't allowed to read this calendar's address from the keychain (error \(s)). Remove the calendar in Eevn and add it again."
    }

    public func save(_ address: String, for id: String) throws {
        remove(id)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id,
                                kSecAttrLabel as String: "Takti calendar address",
                                kSecValueData as String: Data(address.utf8)]
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw FetchError("Couldn't save the address in the keychain (error \(s)).") }
    }

    public func remove(_ id: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id]
        SecItemDelete(q as CFDictionary)
    }

    /// The feed ids that have an item (names only, no secret, so no dialog).
    public func ids() -> [String] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecReturnAttributes as String: true,
                                kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let rows = out as? [[String: Any]] else { return [] }
        return rows.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}

/// Keychain query options that make a read fail instead of showing a dialog: no interaction
/// allowed, and the legacy "fail if UI is needed" flag (as CodexBar's KeychainNoUIQuery does).
public enum NoPrompt {
    public static func apply(_ q: inout [String: Any]) {
        let context = LAContext()
        context.interactionNotAllowed = true
        q[kSecUseAuthenticationContext as String] = context
        q[kSecUseAuthenticationUI as String] = uiFail
    }

    /// kSecUseAuthenticationUIFail, looked up at run time (it is deprecated, so not named directly).
    static let uiFail: CFString = {
        guard let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW) else { return "u_AuthUIF" as CFString }
        defer { dlclose(h) }
        guard let sym = dlsym(h, "kSecUseAuthenticationUIFail") else { return "u_AuthUIF" as CFString }
        return (sym.assumingMemoryBound(to: CFString?.self).pointee) ?? ("u_AuthUIF" as CFString)
    }()
}

/// Test runs of the command line tool only: addresses in a file inside the test home, so
/// separate `eevn` runs can share them without touching the keychain. Used only when
/// TAKTI_SMOKE=1 and TAKTI_HOME are both set; never for a real install.
public struct TestFileFeedSecrets: FeedSecretStore {
    let url: URL
    public init(paths: Paths) { url = paths.root.appendingPathComponent("test-feed-addresses.json") }
    func all() -> [String: String] { JSON.read([String: String].self, from: url) ?? [:] }
    public func address(for id: String) -> String? { all()[id] }
    public func save(_ address: String, for id: String) throws { var a = all(); a[id] = address; try JSON.write(a, to: url) }
    public func remove(_ id: String) { var a = all(); a[id] = nil; try? JSON.write(a, to: url) }
}

/// The command line tool's view of calendar addresses: it has none. Only the app reads or
/// writes the keychain (a separate program would be a separate reader, and macOS would ask
/// for a password). Removing a feed from the command line leaves its item for the app to
/// delete (KeychainFeedSecrets.ids, AppModel.removeOrphanFeedItems).
public struct NoFeedSecrets: FeedSecretStore {
    public init() {}
    public func address(for id: String) -> String? { nil }
    public func save(_ address: String, for id: String) throws {
        throw FetchError("Add calendars by URL in \(Brand.name): Details, Days off, Add calendar by URL. The command line does not use the keychain.")
    }
    public func remove(_ id: String) {}
}

public enum FeedSecrets {
    /// Never the keychain. A test run (TAKTI_SMOKE=1 with TAKTI_HOME set) keeps addresses in
    /// a file inside the test home so separate runs can share them.
    public static func forCommandLine(paths: Paths) -> FeedSecretStore {
        let env = Env.all
        if env["TAKTI_SMOKE"] == "1", let h = env["TAKTI_HOME"], !h.isEmpty { return TestFileFeedSecrets(paths: paths) }
        return NoFeedSecrets()
    }

    /// True when the command line can sync feeds itself (a test run); otherwise it asks the app.
    public static var commandLineSyncsItself: Bool {
        let env = Env.all
        return env["TAKTI_SMOKE"] == "1" && !(env["TAKTI_HOME"] ?? "").isEmpty
    }
}

/// Never let a calendar address reach a log, a diagnostic or status.json.
public enum Redact {
    public static func addresses(_ s: String) -> String {
        s.replacingOccurrences(of: #"(?i)\b(https?|webcals?)://[^\s"',)]+"#, with: "[address hidden]", options: .regularExpression)
    }
}

/// Days-off keyword matching: whole words, any case ("PTO" matches "PTO Friday", not "laptop").
public enum Keywords {
    public static let defaults = ["OOO", "PTO", "No work", "Out of office", "Vacation", "Holiday"]

    public static func matches(_ title: String, _ words: [String]) -> Bool {
        words.contains { w in
            let t = w.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return false }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: t) + "(?![\\p{L}\\p{N}])"
            return title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}

/// Copies each feed's address from Hiljaa's keychain items to Eevn's, once, after the data
/// folder was copied from Hiljaa (migrated.json). Removes nothing. Returns the number copied,
/// or nil when there was nothing to do.
public enum FormerFeeds {
    @discardableResult
    public static func copy(paths: Paths, from old: FeedSecretStore, to new: FeedSecretStore, now: Date = Date()) -> Int? {
        guard var m = JSON.read(RenameMarker.self, from: paths.migrated), m.feedsCopiedAt == nil else { return nil }
        var copied = 0
        var missing: [String] = []
        for feed in FeedStore(paths: paths, secrets: new).load() where new.address(for: feed.id) == nil {
            if let a = old.address(for: feed.id), (try? new.save(a, for: feed.id)) != nil {
                copied += 1
            } else {
                missing.append(feed.id)
            }
        }
        m.feedsCopiedAt = now
        m.feedsCopied = copied
        m.feedsMissing = missing.isEmpty ? nil : missing
        try? JSON.write(m, to: paths.migrated)
        return copied
    }
}

/// feeds.json: the feed list without addresses, plus each feed's last sync.
public struct FeedStore: Sendable {
    public let url: URL
    public let secrets: FeedSecretStore

    public init(paths: Paths, secrets: FeedSecretStore) {
        url = paths.feeds
        self.secrets = secrets
    }

    public func load() -> [CalendarFeed] { JSON.read([CalendarFeed].self, from: url) ?? [] }
    public func save(_ feeds: [CalendarFeed]) { try? JSON.write(feeds, to: url) }

    /// Checks the address, saves it in the secret store and the feed in feeds.json.
    @discardableResult
    public func add(name: String, address: String, role: CalendarFeed.Role) throws -> CalendarFeed {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw FetchError("Give the calendar a name.") }
        guard !load().contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            throw FetchError("There's already a calendar called \(trimmed). Pick another name.")
        }
        guard FeedSync.normalize(address) != nil else {
            throw FetchError("That isn't a calendar address. It should start with https:// or webcal://.")
        }
        let f = CalendarFeed(name: trimmed, role: role)
        try secrets.save(address.trimmingCharacters(in: .whitespacesAndNewlines), for: f.id)
        save(load() + [f])
        return f
    }

    public func remove(_ id: String) {
        secrets.remove(id)
        save(load().filter { $0.id != id })
    }

    public func update(_ id: String, _ body: (inout CalendarFeed) -> Void) {
        var all = load()
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        body(&all[i])
        save(all)
    }
}

/// Fetches and reads a feed. Errors are fixed sentences that never contain the address.
public enum FeedSync {
    /// https or http as is; webcal and webcals become https. Anything else is rejected.
    public static func normalize(_ address: String) -> URL? {
        var s = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = s.lowercased()
        if lower.hasPrefix("webcals://") { s = "https://" + s.dropFirst(10) }
        else if lower.hasPrefix("webcal://") { s = "https://" + s.dropFirst(9) }
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), ["https", "http"].contains(scheme),
              u.host?.isEmpty == false else { return nil }
        return u
    }

    public static func fetch(_ address: String, session: URLSession = .shared) async throws -> String {
        guard let url = normalize(address) else {
            throw FetchError("The saved address isn't a calendar address.")
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("text/calendar", forHTTPHeaderField: "Accept")
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await session.data(for: req) } catch {
            throw FetchError("Couldn't reach the calendar (no connection, or the server didn't answer).")
        }
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            let hint = [401, 403, 404].contains(h.statusCode) ? " The address may have been reset or turned off." : ""
            throw FetchError("The calendar answered with HTTP \(h.statusCode).\(hint)", httpStatus: h.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.contains("BEGIN:VCALENDAR") else {
            throw FetchError("The address didn't return a calendar file.")
        }
        return text
    }

    /// The feed's days from a fetched file: holidays keep every all-day event; days-off
    /// feeds keep events titled with a keyword.
    public static func days(from text: String, role: CalendarFeed.Role, keywords: [String]) -> (days: [String: [String]], unsupported: Int) {
        let p = ICSImport.parse(text)
        var out: [String: [String]] = [:]
        for e in p.events where role == .holidays || Keywords.matches(e.summary, keywords) {
            for d in e.days where !(out[d]?.contains(e.summary) ?? false) {
                out[d, default: []].append(e.summary.isEmpty ? "Day off" : e.summary)
            }
        }
        return (out, p.unsupportedRules)
    }

    /// Syncs one feed and records the result (time, error, days) in feeds.json.
    public static func sync(_ feed: CalendarFeed, store: FeedStore, keywords: [String], now: Date = Date(),
                            fetcher: (String) async throws -> String = { try await fetch($0) }) async {
        guard let address = store.secrets.address(for: feed.id) else {
            let message = store.secrets.readProblem(for: feed.id) ?? "The address is missing from the keychain. Remove this calendar and add it again."
            store.update(feed.id) { $0.lastAttemptAt = now; $0.lastError = message }
            return
        }
        do {
            let text = try await fetcher(address)
            let r = days(from: text, role: feed.role, keywords: keywords)
            store.update(feed.id) {
                $0.lastAttemptAt = now; $0.lastSyncAt = now; $0.lastError = nil
                $0.days = r.days; $0.unsupportedRules = r.unsupported
            }
        } catch {
            let message = Redact.addresses((error as? FetchError)?.description ?? "The calendar couldn't be read.")
            store.update(feed.id) { $0.lastAttemptAt = now; $0.lastError = message }
        }
    }
}

/// calendar-days.json: days off the app found in the Mac's calendars (EventKit), by date.
public struct CalendarDaysCache: Codable, Equatable, Sendable {
    /// Date -> "title • calendar name" entries.
    public var days: [String: [String]]
    public var at: Date
    public init(days: [String: [String]], at: Date) {
        self.days = days
        self.at = at
    }
}
