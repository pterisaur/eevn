import Foundation
import Security

/// Calendar addresses kept in the keychain through macOS's own keychain tool,
/// `/usr/bin/security` (service "com.pterisaur.eevn.feeds", label "Eevn calendar address").
///
/// Why the tool and not Eevn itself: Eevn is signed without an Apple team, so macOS ties a
/// keychain item Eevn saves to that exact build. Every update is a new build, and macOS then
/// asks for the login password before the new build can read the item again (the "Eevn wants
/// to access key" dialog). The tool is Apple's, the same program in every build of Eevn, so an
/// item it saved stays readable without asking. It is how Eevn already reads Claude Code's
/// sign-in (`SecurityTool`). The trade: any program running as this user can read the
/// address through the same tool without a dialog, as with Claude Code's own sign-in.
///
/// The address travels only on the tool's standard input (saving) and standard output
/// (reading), never on a command line, in a log or in a file.
public struct ToolFeedSecrets: FeedSecretStore {
    public static let service = "com.pterisaur.eevn.feeds"
    public static let label = "Eevn calendar address"
    public let service: String
    public init(service: String = ToolFeedSecrets.service) { self.service = service }

    public func address(for id: String) -> String? {
        guard case .value(let d) = SecurityTool.run(["find-generic-password", "-s", service, "-a", id, "-w"], timeout: 5)
        else { return nil }
        return String(data: SecurityTool.unhex(d) ?? d, encoding: .utf8)
    }

    public func readProblem(for id: String) -> String? {
        if case .needsUser = SecurityTool.run(["find-generic-password", "-s", service, "-a", id], timeout: 5) {
            return "\(Brand.name) wasn't allowed to read this calendar's address from the keychain. Remove the calendar in \(Brand.name) and add it again."
        }
        return nil
    }

    public func save(_ address: String, for id: String) throws {
        guard let line = Self.addLine(service: service, account: id, address: address) else {
            throw FetchError("That address has a space, quote or backslash in it. Copy the calendar's address again and paste it as one line.")
        }
        remove(id)
        _ = SecurityTool.run(["-i"], input: Data(line.utf8), timeout: 10)
        guard self.address(for: id) == address else {
            throw FetchError("Couldn't save the address in the keychain.")
        }
    }

    public func remove(_ id: String) {
        _ = SecurityTool.run(["delete-generic-password", "-s", service, "-a", id], timeout: 5)
    }

    /// The feed ids that have an item (attributes only, no secret, so no dialog).
    public func ids() -> [String] { KeychainAttributes.accounts(service: service) }

    /// The one line `security -i` reads to save an item. Nil when the address can't be passed
    /// safely as one quoted word (calendar addresses never need a space, quote or backslash).
    static func addLine(service: String, account: String, address: String) -> String? {
        let bad = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"\\"))
        guard !address.isEmpty, address.rangeOfCharacter(from: bad) == nil,
              account.rangeOfCharacter(from: bad) == nil else { return nil }
        return "add-generic-password -U -s \(service) -a \"\(account)\" -l \"\(label)\" -w \"\(address)\"\n"
    }
}

enum KeychainAttributes {
    /// Accounts of the generic-password items with this service. Attributes only: reading
    /// them never asks for a password.
    static func accounts(service: String) -> [String] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecReturnAttributes as String: true,
                                kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let rows = out as? [[String: Any]] else { return [] }
        return rows.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}

/// The items earlier builds saved themselves (service "com.pterisaur.takti.feeds", label
/// "Takti calendar address"), which only the build that saved them can read without asking.
public protocol OldFeedItems: Sendable {
    func ids() -> [String]
    /// May show macOS's password dialog once. Nil on Deny, cancel or a missing item.
    func readAllowingPrompt(_ id: String) -> String?
    /// Never shows a dialog: true when the item is gone afterward.
    func removeQuietly(_ id: String) -> Bool
}

public struct LegacyFeedItems: OldFeedItems {
    public let service: String
    public init(service: String = KeychainFeedSecrets.service) { self.service = service }

    public func ids() -> [String] { KeychainAttributes.accounts(service: service) }

    public func readAllowingPrompt(_ id: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// With keychain interaction switched off for the call, a delete that would need the
    /// password fails instead of asking (tested on the test Mac: a later build's delete went
    /// through without a dialog).
    public func removeQuietly(_ id: String) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: id]
        SecKeychainSetUserInteractionAllowed(false)
        let s = SecItemDelete(q as CFDictionary)
        SecKeychainSetUserInteractionAllowed(true)
        return s == errSecSuccess || s == errSecItemNotFound
    }
}

/// keychain-moved.json: written before the move starts, so a Deny, a quit or a crash during
/// the dialog never makes Eevn ask again on the next launch.
public struct KeychainMoveMarker: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var finishedAt: Date?
    /// Feeds whose address now lives under the Eevn name.
    public var moved: [String] = []
    /// Feeds whose old item could not be read (Deny or cancel); they show as needing the
    /// address again.
    public var unreadable: [String] = []
    /// Old items that could not be removed without a dialog, so they were left in place.
    /// Nothing reads them again.
    public var oldLeft: [String] = []
    /// Launches that started the move. A move cut off before it finished (Eevn quit or the
    /// Mac restarted while the dialog was up) is tried again, up to `KeychainMove.maxAttempts`.
    public var attempts: Int?
}

/// Moves calendar addresses from the items earlier builds saved to `ToolFeedSecrets`, once.
/// At most one macOS dialog per address (one in practice: a single calendar by URL).
public enum KeychainMove {
    public static func markerURL(_ paths: Paths) -> URL { paths.root.appendingPathComponent("keychain-moved.json") }
    /// A Deny or Cancel finishes the move, so this caps only launches cut off mid-dialog.
    public static let maxAttempts = 3

    /// Returns the marker when this call did the move, nil when it finished before (or was
    /// cut off `maxAttempts` times).
    @discardableResult
    public static func run(paths: Paths, feedIDs: [String], from old: OldFeedItems, to new: FeedSecretStore,
                           now: Date = Date()) -> KeychainMoveMarker? {
        let url = markerURL(paths)
        var tries = 1
        if FileManager.default.fileExists(atPath: url.path) {
            guard let prev = JSON.read(KeychainMoveMarker.self, from: url), prev.finishedAt == nil,
                  (prev.attempts ?? 1) < maxAttempts else { return nil }
            tries = (prev.attempts ?? 1) + 1
        }
        var m = KeychainMoveMarker(startedAt: now)
        m.attempts = tries
        // Written first: whatever happens during a dialog, this never runs again.
        guard (try? JSON.write(m, to: url)) != nil else { return nil }
        let keep = Set(feedIDs)
        for id in old.ids() {
            guard keep.contains(id) else {
                // A calendar removed earlier: its address is not needed.
                if !old.removeQuietly(id) { m.oldLeft.append(id) }
                continue
            }
            if new.address(for: id) == nil {
                guard let a = old.readAllowingPrompt(id), (try? new.save(a, for: id)) != nil, new.address(for: id) == a else {
                    m.unreadable.append(id)
                    continue
                }
                m.moved.append(id)
            }
            if !old.removeQuietly(id) { m.oldLeft.append(id) }
        }
        m.finishedAt = now
        try? JSON.write(m, to: url)
        return m
    }
}
