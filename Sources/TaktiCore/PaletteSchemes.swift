import Foundation
import PaceCore

/// The color schemes a person will be able to pick (phase 1: definitions only, not wired to
/// any view). Each has the same parts as the shipped "blue-purple-red": an under-share end,
/// a neutral at the even-share line and an over-share end, in light and dark; the pace colors
/// come from those three the same way (`Palette.pace`); pace words use a text shade of the same
/// hue (`paceText`); the unspent gray and the carry-over stripes stay the shared grays.
public struct PaletteScheme: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let light: Palette.Ends
    public let dark: Palette.Ends
    /// Chat squares for under, neutral and over. The Today row uses all three; the Month row
    /// uses only under and over.
    public let squares: (under: String, neutral: String, over: String)
    /// Chat dots for behind, on pace and ahead (far ahead uses the ahead dot).
    public let dots: (behind: String, onPace: String, ahead: String)
    /// Where the emoji can't match the scheme's colors, in plain words.
    public let emojiGap: String?

    public func ends(dark d: Bool) -> Palette.Ends { d ? dark : light }

    /// Pace word colors: `pace` brought to 4.5:1 on the popover (`Palette.textShade`).
    public func paceText(_ s: PaceState, dark d: Bool) -> RGB { Palette.textShade(pace(s, dark: d), dark: d) }

    /// Pace colors for dots and fills, the same rule as `Palette.pace`.
    public func pace(_ s: PaceState, dark d: Bool) -> RGB {
        let e = ends(dark: d)
        switch s {
        case .behind: return e.blue
        case .onPace: return e.neutral
        case .ahead: return Palette.mix(e.neutral, e.crimson, Palette.aheadMix)
        case .farAhead: return e.crimson
        }
    }

    /// A bar's color from its height, the same rule as `Palette.bar`.
    public func bar(height h: Double, line: Double, dark d: Bool) -> RGB {
        let e = ends(dark: d)
        if h >= line {
            let span = line * (Palette.crimsonAt - 1)
            return Palette.mix(e.neutral, e.crimson, span > 0 ? min(1, (h - line) / span) : 1)
        }
        let span = line - Heights.minimum
        return Palette.mix(e.neutral, e.blue, span > 0 ? min(1, (line - h) / span) : 1)
    }
}

extension Palette {
    /// One end from OKLCH: lightness, chroma, hue; chroma is lowered until it fits sRGB.
    public static func oklch(_ L: Double, _ C: Double, _ h: Double) -> RGB {
        var c = C
        while c > 0 {
            let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
            if inGamut(L, a, b) { return rgb(L, a, b) }
            c -= 0.002
        }
        return rgb(L, 0, 0)
    }

    static func inGamut(_ L: Double, _ A: Double, _ B: Double) -> Bool {
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        let v = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                 -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                 -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
        return v.allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 }
    }

    /// OKLCH of an sRGB color: (L, C, h in degrees).
    public static func lch(_ c: RGB) -> (L: Double, C: Double, h: Double) {
        let (L, a, b) = lab(c)
        var h = atan2(b, a) * 180 / .pi
        if h < 0 { h += 360 }
        return (L, (a * a + b * b).squareRoot(), h)
    }

    /// Fills are the owner's chosen picks (2026-12-16, "try these"), so a fill below 3:1 on the
    /// popover is her choice: the report lists every fill's contrast and nothing is tuned to
    /// pass. Pace words still reach 4.5:1 through `paceText`, which shades her fill.
    public static func fillBelow3ByChoice(_ scheme: String, _ s: PaceState, dark: Bool) -> Bool { true }

    /// One value per named color in each mode, everywhere it is used: the owner's chosen fills
    /// (2026-12-16), red excepted (the rose she kept). Green is her teal-green, used by every
    /// green-sand palette; leaf is her plain green, blue-green-yellow's middle.
    public enum Named {
        public static func blue(dark: Bool) -> String { dark ? "54A2FF" : "337DFD" }
        public static func purple(dark: Bool) -> String { dark ? "C280FF" : "AC51FB" }
        public static func red(dark: Bool) -> String { dark ? "FF5C7C" : "C2184A" }
        public static func green(dark: Bool) -> String { dark ? "43CCBB" : "0FB8A4" }
        public static func leaf(dark: Bool) -> String { dark ? "64D572" : "3EC950" }
        public static func gold(dark: Bool) -> String { dark ? "FFD857" : "FFC033" }
        public static func orange(dark: Bool) -> String { dark ? "FDA63F" : "FF8A29" }
        public static func sand(dark: Bool) -> String { dark ? "E0D2BF" : "D3BFA6" }
    }

    /// Which named color each scheme uses for under, neutral and over.
    public static let schemeColorNames: [String: [String]] = [
        "blue-purple-red": ["blue", "purple", "red"], "blue-sand-orange": ["blue", "sand", "orange"],
        "green-sand-yellow": ["green", "sand", "gold"], "green-sand-purple": ["green", "sand", "purple"],
        "green-sand-red": ["green", "sand", "red"], "blue-green-yellow": ["blue", "leaf", "gold"],
        "green-blue-purple": ["green", "blue", "purple"], "green-yellow-red": ["green", "gold", "red"],
        "yellow-orange-red": ["gold", "orange", "red"],
    ]

    /// Schemes below the color-vision bar with the owner's chosen fills (2026-12-16), by mode, with
    /// the score they get and the pair behind it. Recorded, not tuned away: the fixes are
    /// proposals for her (docs/palettes/report.txt).
    public static let colorVisionExceptions: [String: Double] = [
        // Blue vs purple, deuteranopia.
        "blue-purple-red light": 0.017, "blue-purple-red dark": 0.024,
        // Green vs yellow, protanopia.
        "blue-green-yellow light": 0.0435, "blue-green-yellow dark": 0.0675,
        // Sand vs yellow, tritanopia.
        "green-sand-yellow light": 0.060, "green-sand-yellow dark": 0.0395,
        // Green vs sand, protanopia.
        "green-sand-purple light": 0.0645, "green-sand-purple dark": 0.0565,
        "green-sand-red light": 0.0645, "green-sand-red dark": 0.0565,
        // Blue vs purple, deuteranopia (teal-green vs blue is not the lowest pair).
        "green-blue-purple light": 0.017, "green-blue-purple dark": 0.024,
        // Green vs the ahead mix (light) and green vs red (dark), deuteranopia.
        "green-yellow-red light": 0.117, "green-yellow-red dark": 0.0925,
        // Yellow vs orange, deuteranopia.
        "yellow-orange-red light": 0.0935, "yellow-orange-red dark": 0.0955,
    ]

    static func e(_ u: String, _ n: String, _ o: String) -> Ends {
        Ends(blue: RGB(hex: u), neutral: RGB(hex: n), crimson: RGB(hex: o))
    }

    static func named(_ id: String, dark: Bool) -> Ends {
        func hex(_ n: String) -> String {
            switch n {
            case "blue": return Named.blue(dark: dark)
            case "purple": return Named.purple(dark: dark)
            case "red": return Named.red(dark: dark)
            case "green": return Named.green(dark: dark)
            case "leaf": return Named.leaf(dark: dark)
            case "sand": return Named.sand(dark: dark)
            case "gold": return Named.gold(dark: dark)
            default: return Named.orange(dark: dark)
            }
        }
        let r = schemeColorNames[id]!
        return e(hex(r[0]), hex(r[1]), hex(r[2]))
    }

    /// The nine schemes, the default (blue-purple-red, which `Palette.ends` also returns) first.
    public static let schemes: [PaletteScheme] = [
        PaletteScheme(id: "blue-purple-red", name: "Blue, purple, red",
                      light: named("blue-purple-red", dark: false), dark: named("blue-purple-red", dark: true),
                      squares: ("\u{1F7E6}", "\u{1F7EA}", "\u{1F7E5}"), dots: ("\u{1F535}", "\u{1F7E3}", "\u{1F534}"),
                      emojiGap: nil),
        PaletteScheme(id: "blue-green-yellow", name: "Blue, green, yellow",
                      light: named("blue-green-yellow", dark: false), dark: named("blue-green-yellow", dark: true),
                      squares: ("\u{1F7E6}", "\u{1F7E9}", "\u{1F7E8}"), dots: ("\u{1F535}", "\u{1F7E2}", "\u{1F7E1}"),
                      emojiGap: "The yellow emoji is close to the gold."),
        PaletteScheme(id: "blue-sand-orange", name: "Blue, sand, orange",
                      light: named("blue-sand-orange", dark: false), dark: named("blue-sand-orange", dark: true),
                      squares: ("\u{1F7E6}", "\u{1F7E6}", "\u{1F7E7}"), dots: ("\u{1F535}", "\u{1F535}", "\u{1F7E0}"),
                      emojiGap: "No sand emoji: on pace shows the first color in the Today row too."),
        PaletteScheme(id: "green-sand-yellow", name: "Green, sand, yellow",
                      light: named("green-sand-yellow", dark: false), dark: named("green-sand-yellow", dark: true),
                      squares: ("\u{1F7E9}", "\u{1F7E9}", "\u{1F7E8}"), dots: ("\u{1F7E2}", "\u{1F7E2}", "\u{1F7E1}"),
                      emojiGap: "No sand emoji: on pace shows the first color in the Today row too. The yellow emoji is close to the gold."),
        PaletteScheme(id: "green-sand-purple", name: "Green, sand, purple",
                      light: named("green-sand-purple", dark: false), dark: named("green-sand-purple", dark: true),
                      squares: ("\u{1F7E9}", "\u{1F7E9}", "\u{1F7EA}"), dots: ("\u{1F7E2}", "\u{1F7E2}", "\u{1F7E3}"),
                      emojiGap: "No sand emoji: on pace shows the first color in the Today row too."),
        PaletteScheme(id: "green-sand-red", name: "Green, sand, red",
                      light: named("green-sand-red", dark: false), dark: named("green-sand-red", dark: true),
                      squares: ("\u{1F7E9}", "\u{1F7E9}", "\u{1F7E5}"), dots: ("\u{1F7E2}", "\u{1F7E2}", "\u{1F534}"),
                      emojiGap: "No sand emoji: on pace shows the first color in the Today row too."),
        PaletteScheme(id: "green-blue-purple", name: "Green, blue, purple",
                      light: named("green-blue-purple", dark: false), dark: named("green-blue-purple", dark: true),
                      squares: ("\u{1F7E9}", "\u{1F7E6}", "\u{1F7EA}"), dots: ("\u{1F7E2}", "\u{1F535}", "\u{1F7E3}"),
                      emojiGap: nil),
        PaletteScheme(id: "green-yellow-red", name: "Green, yellow, red",
                      light: named("green-yellow-red", dark: false), dark: named("green-yellow-red", dark: true),
                      squares: ("\u{1F7E9}", "\u{1F7E8}", "\u{1F7E5}"), dots: ("\u{1F7E2}", "\u{1F7E1}", "\u{1F534}"),
                      emojiGap: nil),
        PaletteScheme(id: "yellow-orange-red", name: "Yellow, orange, red",
                      light: named("yellow-orange-red", dark: false), dark: named("yellow-orange-red", dark: true),
                      squares: ("\u{1F7E8}", "\u{1F7E7}", "\u{1F7E5}"), dots: ("\u{1F7E1}", "\u{1F7E0}", "\u{1F534}"),
                      emojiGap: nil),
    ]

    /// A pace word's color: the fill when it reaches 4.5:1 on the popover, otherwise the same
    /// hue and chroma moved darker (light mode) or lighter (dark mode) until it does.
    public static func textShade(_ c: RGB, dark: Bool) -> RGB {
        let bg = popoverBackground(dark: dark)
        if contrast(c, bg) >= 4.5 { return c }
        let l = lch(c)
        var L = l.L
        while L > 0.05 && L < 0.98 {
            L += dark ? 0.005 : -0.005
            let t = oklch(L, l.C, l.h)
            if contrast(t, bg) >= 4.5 { return t }
        }
        return primaryText(dark: dark)
    }

    /// Ids from before tan was renamed sand and teal folded into green (2026-12-16), still
    /// accepted wherever a saved or typed palette id is read.
    public static let schemeAliases: [String: String] = [
        "blue-tan-orange": "blue-sand-orange", "green-tan-yellow": "green-sand-yellow",
        "green-tan-purple": "green-sand-purple",
        "teal-tan-purple": "green-sand-purple", "teal-sand-purple": "green-sand-purple",
        "teal-tan-red": "green-sand-red", "teal-sand-red": "green-sand-red",
    ]

    /// The scheme for an id (old tan and teal ids included); the default for nil or an unknown id.
    public static func scheme(_ id: String?) -> PaletteScheme {
        let key = id.map { schemeAliases[$0] ?? $0 }
        return schemes.first { $0.id == key } ?? schemes[0]
    }

    // MARK: Checks

    /// WCAG contrast ratio between two colors.
    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func lum(_ c: RGB) -> Double {
            0.2126 * lin(Double(c.r) / 255) + 0.7152 * lin(Double(c.g) / 255) + 0.0722 * lin(Double(c.b) / 255)
        }
        let x = lum(a), y = lum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    public enum Vision: String, CaseIterable, Sendable { case deuteranopia, protanopia, tritanopia }

    /// Full-severity color-vision simulation (Machado, Oliveira and Fernandes 2009), in linear sRGB.
    public static func simulate(_ c: RGB, _ v: Vision) -> RGB {
        let m: [[Double]]
        switch v {
        case .protanopia: m = [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]]
        case .deuteranopia: m = [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]]
        case .tritanopia: m = [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]]
        }
        let x = [lin(Double(c.r) / 255), lin(Double(c.g) / 255), lin(Double(c.b) / 255)]
        let y = m.map { row in min(1, max(0, row[0] * x[0] + row[1] * x[1] + row[2] * x[2])) }
        return RGB(Int((unlin(y[0]) * 255).rounded()), Int((unlin(y[1]) * 255).rounded()), Int((unlin(y[2]) * 255).rounded()))
    }

    /// Perceptual distance (OKLab) between two colors.
    public static func distance(_ a: RGB, _ b: RGB) -> Double {
        let p = lab(a), q = lab(b)
        return ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1) + (p.2 - q.2) * (p.2 - q.2)).squareRoot()
    }
}
