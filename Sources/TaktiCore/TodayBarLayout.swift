import Foundation

/// Where the Today bar's tick and time label sit. The label is centered under the 2 pt tick
/// and kept inside the bar at either end of the workday.
public enum TodayBarLayout {
    public static let tickWidth = 2.0
    public static let labelWidth = 48.0

    /// The tick's left edge for a pace mark at `fraction` (0...1) of a bar `width` wide.
    public static func tickX(fraction: Double, width: Double) -> Double {
        min(width - tickWidth, max(0, fraction * width))
    }

    /// The label box's left edge: centered on the tick, clamped to 0...width - labelWidth.
    public static func labelX(tickX: Double, width: Double) -> Double {
        min(width - labelWidth, max(0, tickX + tickWidth / 2 - labelWidth / 2))
    }
}
