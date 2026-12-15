import Foundation

/// Which palette the terminal status line uses.
public enum StatusLineTheme {
    /// From COLORFGBG ("fg;bg" or "fg;default;bg", ANSI color numbers, set by Terminal-like
    /// apps): a light background is 7 or 15. Nil when it is not set or not understood.
    public static func isLight(colorfgbg: String?) -> Bool? {
        guard let v = colorfgbg, let last = v.split(separator: ";").last, let bg = Int(last) else { return nil }
        return bg == 7 || bg == 15
    }
}
