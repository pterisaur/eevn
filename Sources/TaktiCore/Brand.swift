import Foundation

/// The product's name lives here and only here, so a rename is one edit
/// (plus the bundle id in scripts/bundle.sh, which reads these values).
public enum Brand {
    public static let name = "Eevn"
    /// Kept from Takti on purpose (renamed to Eevn 2026-12-18): changing the bundle id, the
    /// data folder or the keychain names would reset keychain "Always Allow" and calendar access.
    public static let bundleID = "com.pterisaur.takti"
    public static let dataFolderName = "Takti"
    /// Clicking a widget opens eevn://month: the This month window.
    public static let urlScheme = "eevn"
    public static let monthURL = URL(string: "eevn://month")!
    public static let widgetKind = "EevnToday"
    public static let cliName = "eevn"
    /// The command's name before Eevn, installed as a link to `eevn` so scripts and the
    /// Claude Code status line written for it keep working.
    public static let aliasCLIName = "takti"
    public static let version = "0.5.2"

    /// The name before Takti (2026-12-15). Read once, to carry data, feeds and the login
    /// item over; the `hiljaa` command still works as another name for `takti`.
    public static let formerName = "Hiljaa"
    public static let formerCLIName = "hiljaa"
    public static let formerBundleID = "com.pterisaur.hiljaa"
}

/// The environment, with each HILJAA_* variable also readable as TAKTI_* (the TAKTI_
/// one wins when both are set), so scripts written before the rename keep working.
public enum Env {
    public static var all: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (k, v) in env where k.hasPrefix("HILJAA_") {
            let renamed = "TAKTI_" + k.dropFirst("HILJAA_".count)
            if env[renamed] == nil { env[renamed] = v }
        }
        return env
    }
}

/// The current time. With a test home (TAKTI_HOME) set, TAKTI_NOW (ISO 8601) pins it,
/// so fixtures and screenshots render a fixed moment. The real data folder never uses it.
public enum Clock {
    public static func now() -> Date {
        let env = Env.all
        if let h = env["TAKTI_HOME"], !h.isEmpty, let s = env["TAKTI_NOW"],
           let d = ISO8601DateFormatter().date(from: s) { return d }
        return Date()
    }
}
