import Foundation

/// Fallback when the account reading fails (for example an expired Claude Code sign-in):
/// TokenTracker's cache, tried before CodexBar's widget snapshot. It keeps the cap's
/// percentage, not dollars, so dollars are that percent of the cap.
///
/// Uses `tools.claude` only when it is a snapshot of a monthly cap: `source` "snapshot",
/// `monthlyCap` true, `sessionUsedPercent` (percent of the cap) and `updatedAt` (the
/// entry's own, else the file's). Older than 36 hours counts as no reading.
public enum TokenTrackerCache {
    public static let label = "TokenTracker cache"
    public static let maxAge: TimeInterval = 36 * 3600

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/tokentracker/status.json")
    }

    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    public static func read(url: URL = defaultURL, capDollars: Double, now: Date = Date()) throws -> Reading {
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw FetchError("No TokenTracker cache file.")
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let claude = (obj["tools"] as? [String: Any])?["claude"] as? [String: Any]
        else { throw FetchError("TokenTracker cache has no Claude entry.") }
        guard claude["source"] as? String == "snapshot", claude["monthlyCap"] as? Bool == true,
              let pct = OAuthUsage.num(claude["sessionUsedPercent"])
        else { throw FetchError("TokenTracker cache has no monthly cap snapshot for Claude.") }
        guard let updated = date(claude["updatedAt"]) ?? date(obj["updatedAt"]) else {
            throw FetchError("TokenTracker cache has no update time.")
        }
        guard now.timeIntervalSince(updated) <= maxAge else {
            throw FetchError("TokenTracker cache is more than 36 hours old.")
        }
        var r = Reading(takenAt: updated, usedDollars: pct / 100 * capDollars, limitDollars: capDollars,
                        source: "tokentracker", resetsAt: date(claude["sessionResetsAt"]))
        r.note = "From the \(label)"
        return r
    }
}
