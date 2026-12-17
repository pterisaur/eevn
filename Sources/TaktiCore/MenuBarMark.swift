import Foundation
import PaceCore

/// What the menu bar mark shows. Bars light 1 of 3 when ahead (far ahead too), 2 on pace,
/// 3 behind and none when out of budget; unlit bars are solid pale tint, never outlines. The
/// gauge, like the bars, shows the headroom left: a ring filled clockwise from the top, full
/// behind and emptying as pace runs ahead, the rest of the ring pale tint; out
/// of budget it is an empty pale ring, like the unlit bars. The Claude logo and "none" never
/// change out of budget: the logo draws as far ahead, at full strength.
public enum MenuBarMarkState: CaseIterable, Sendable {
    case behind, onPace, ahead, farAhead, out

    /// The pale tint: unlit bars and the gauge's unfilled ring, drawn at
    /// this share of the menu bar's text color, in color mode and black and white alike.
    public static let paleAlpha = 0.28

    public var name: String {
        switch self {
        case .behind: return "Behind"
        case .onPace: return "On pace"
        case .ahead: return "Ahead"
        case .farAhead: return "Far ahead"
        case .out: return "Out of budget"
        }
    }

    /// Bars lit, from the shortest.
    public var litBars: Int {
        switch self {
        case .behind: return 3
        case .onPace: return 2
        case .ahead, .farAhead: return 1
        case .out: return 0
        }
    }

    /// The share of the gauge's ring that is filled, clockwise from the top. Like the bars, the
    /// gauge shows the headroom left (the owner, 2026-12-17): full behind, two thirds on pace,
    /// one third ahead, a sliver (15%, first chosen as the least that shows on an 11 pt ring; at 15 pt it is wider) far ahead, none out of budget.
    public var ringFill: Double {
        switch self {
        case .behind: return 1
        case .onPace: return 0.67
        case .ahead: return 0.33
        case .farAhead: return 0.15
        case .out: return 0
        }
    }

    /// How full the mark is, 0 to 1, for any shape with a fill: lit bars out of three, or the
    /// gauge's ring. Every filled mark empties the same way as pace runs ahead.
    public func fill(_ shape: String) -> Double {
        switch shape {
        case "bars": return Double(litBars) / 3
        case "gauge": return ringFill
        default: return 1
        }
    }

    /// The menu bar shapes' saved names (the `menuBarMark` default).
    public static let shapeNames = ["bars", "gauge", "claude", "none"]
    /// The shape for a saved preference: a valid saved choice always wins, and a saved
    /// "metronome" (the gauge's former shape) is the gauge. A never-set or unknown one is bars,
    /// the default.
    public static func shapeName(saved: String?) -> String {
        if saved == "metronome" { return "gauge" }
        if let s = saved, shapeNames.contains(s) { return s }
        return "bars"
    }

    /// The shape from the settings, else the app's older `menuBarMark` default (so a choice saved
    /// before Settings > Appearance existed is kept), else bars.
    public static func shapeName(setting: String?, legacy: String?) -> String {
        if let s = setting, s == "metronome" || shapeNames.contains(s) { return shapeName(saved: s) }
        return shapeName(saved: legacy)
    }

    /// The color modes: the palette's pace colors, or black and white (a template image).
    public static let colorNames = ["palette", "mono"]
    /// Palette colors unless black and white was chosen (the approved design shows palette
    /// colors selected).
    public static func usesPaletteColors(_ saved: String?) -> Bool { saved != "mono" }

    public init(_ s: PaceState) {
        switch s {
        case .behind: self = .behind
        case .onPace: self = .onPace
        case .ahead: self = .ahead
        case .farAhead: self = .farAhead
        }
    }

    /// Out of budget: the monthly cap is used up, or today's allowance is spent on a workday.
    public static func of(_ st: Status) -> MenuBarMarkState {
        if st.plan?.capUsedUp == true { return .out }
        if let p = st.plan, let a = p.allowance, p.spentToday >= a - 1e-9, st.today?.isWorkday == true { return .out }
        return MenuBarMarkState(st.paceState)
    }
}
