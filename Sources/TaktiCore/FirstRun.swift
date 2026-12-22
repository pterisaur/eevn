import Foundation

/// What the menu bar panel and `eevn status` say before the first reading, in plain words,
/// from the last fetch's error.
public enum FirstRun {
    /// The account answered, and it has no monthly spend cap (or it is turned off).
    public static func noCap(_ lastError: String?) -> Bool {
        guard let e = lastError else { return false }
        return e.contains("no monthly spend cap") || e.contains("spend cap is turned off") || e.contains("cap but no spend")
    }

    public static func notice(lastError: String?, attempted: Bool) -> String {
        guard let e = lastError else {
            return attempted
                ? "Reading your Claude limit. Press Refresh if nothing shows in a minute."
                : "Reading your Claude limit from Claude Code\u{2019}s sign-in. This takes a few seconds."
        }
        if e.contains("No Claude Code sign-in") {
            return "Claude Code isn\u{2019}t signed in on this Mac. Open Claude Code, sign in, then press Refresh."
        }
        if e.contains("Sign-in unavailable") {
            return "macOS didn\u{2019}t let \(Brand.name) read Claude Code\u{2019}s sign-in. Open Claude Code once, then press Refresh."
        }
        if noCap(e) {
            return "This Claude account reports no monthly spend cap and no weekly limit, so there is nothing to pace."
        }
        if e.contains("expired") || e.contains("(401)") {
            return "Claude Code\u{2019}s sign-in has expired. Use Claude Code once, then press Refresh."
        }
        if e.contains("429") {
            return "The usage service asked \(Brand.name) to slow down. It will try again in a few minutes."
        }
        return "Couldn\u{2019}t read your Claude limit: \(e) Press Refresh to try again."
    }
}
