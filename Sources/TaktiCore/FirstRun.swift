import Foundation

/// What the menu bar panel and `takti status` say before the first reading, in plain words,
/// from the last fetch's error (never the error's technical fallback list).
public enum FirstRun {
    public static func notice(lastError: String?, attempted: Bool) -> String {
        guard let e = lastError else {
            return attempted
                ? "Reading your monthly cap. Press Refresh if nothing shows in a minute."
                : "Reading your monthly cap from Claude Code\u{2019}s sign-in. This takes a few seconds."
        }
        if e.contains("No Claude Code sign-in") {
            return "Claude Code isn\u{2019}t signed in on this Mac. Open Claude Code, sign in with your company\u{2019}s Enterprise account, then press Refresh."
        }
        if e.contains("Sign-in unavailable") {
            return "macOS didn\u{2019}t let \(Brand.name) read Claude Code\u{2019}s sign-in. Open Claude Code once, then press Refresh."
        }
        if e.contains("no monthly spend cap") || e.contains("spend cap is turned off") || e.contains("cap but no spend") {
            return "This Claude account has no monthly spend cap to pace. \(Brand.name) works with Claude Enterprise accounts that have one; sign in to Claude Code with that account."
        }
        if e.contains("expired") || e.contains("(401)") {
            return "Claude Code\u{2019}s sign-in has expired. Use Claude Code once, then press Refresh."
        }
        if e.contains("429") {
            return "The usage service asked \(Brand.name) to slow down. It will try again in a few minutes."
        }
        let first = e.components(separatedBy: " Fallback:").first ?? e
        return "Couldn\u{2019}t read the monthly cap: \(first) Press Refresh to try again."
    }
}
