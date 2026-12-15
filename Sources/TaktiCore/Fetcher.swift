import Foundation

/// Gets a cap reading: the account's own numbers first, then TokenTracker's cache, then
/// CodexBar's snapshot.
/// Keeps the sign-in in memory so the keychain is read once per token, not every 5 minutes.
public actor UsageFetcher {
    private var credentials: ClaudeCredentials?
    /// One line about the last fetch: source, sign-in expiry, HTTP status. Never the token.
    public private(set) var diagnostics: String?

    public init() {}

    public func fetch(capFallbackDollars: Double) async -> Result<Reading, Error> {
        var problems: [String] = []
        var diag: [String] = []
        do {
            let creds = try currentCredentials()
            diag.append("Sign-in: \(creds.origin), expires \(ClaudeCredentials.stamp(creds.expiresAt))")
            if creds.isExpired {
                credentials = nil
                diag.append("expired, not sent")
                throw FetchError("The Claude Code sign-in has expired. Use Claude Code once to refresh it.")
            }
            do {
                let r = try await OAuthUsage.fetch(token: creds.accessToken, capFallbackDollars: capFallbackDollars)
                diag.append("usage endpoint HTTP 200")
                diagnostics = diag.joined(separator: "; ")
                return .success(r)
            } catch {
                let code = (error as? FetchError)?.httpStatus
                diag.append(code.map { "usage endpoint HTTP \($0)" } ?? "usage endpoint unreachable")
                if code == 401 { credentials = nil }
                throw error
            }
        } catch {
            problems.append(String(describing: error))
        }
        do {
            var r = try TokenTrackerCache.read(capDollars: capFallbackDollars)
            r.note = "Account reading failed, using the \(TokenTrackerCache.label): \(problems.joined(separator: " "))"
            diag.append("used the \(TokenTrackerCache.label)")
            diagnostics = diag.joined(separator: "; ")
            return .success(r)
        } catch {
            problems.append(String(describing: error))
            diag.append("\(TokenTrackerCache.label) not usable")
        }
        do {
            var r = try CodexBarSnapshot.read(capDollars: capFallbackDollars)
            r.source = "snapshot"
            r.note = "Account reading failed, using CodexBar's snapshot: \(problems.joined(separator: " "))"
            diag.append("used CodexBar's snapshot")
            diagnostics = diag.joined(separator: "; ")
            return .success(r)
        } catch {
            problems.append(String(describing: error))
            diag.append("CodexBar snapshot failed")
        }
        diagnostics = diag.joined(separator: "; ")
        return .failure(FetchError(problems.joined(separator: " Fallback: ")))
    }

    private func currentCredentials() throws -> ClaudeCredentials {
        if let c = credentials, !c.isExpired { return c }
        let c = try ClaudeCredentials.load()
        credentials = c
        return c
    }
}
