import Foundation
import PaceCore

/// An sRGB color as 0...255 components.
public struct RGB: Equatable, Hashable, Sendable, CustomStringConvertible {
    public var r: Int
    public var g: Int
    public var b: Int

    public init(_ r: Int, _ g: Int, _ b: Int) { self.r = r; self.g = g; self.b = b }

    public init(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = Int(s, radix: 16) ?? 0
        self.init((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)
    }

    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    public var description: String { hex }
}

/// "Cool to warm B+ vibrant": color follows bar height against the even-share line,
/// blended continuously in OKLab. Same math as the reference script (bp.py).
public enum Palette {
    public struct Ends: Sendable {
        public let blue: RGB
        public let neutral: RGB
        public let crimson: RGB
    }

    /// The default palette's ends (blue, purple, red), the owner's fills (2026-12-16). A chosen
    /// palette comes from `scheme(_:)`; `pace` and `bar` here are the default palette's.
    public static func ends(dark: Bool) -> Ends { named("blue-purple-red", dark: dark) }

    /// Future days, empty days and the today bar's track.
    public static func unspent(dark: Bool) -> RGB { RGB(hex: dark ? "3C3E46" : "DCDDE2") }
    /// The carried-over block in today's column and the today bar.
    /// Carryover is unspent budget: the exact unspent gray with diagonal stripes in this
    /// gray, darker in light mode and lighter in dark mode, wide enough to read at 4 pt.
    public static func carryStripe(dark: Bool) -> RGB { RGB(hex: dark ? "6E717E" : "A3A6B1") }
    /// Secondary text, the pace tick and its time label.
    public static func secondaryText(dark: Bool) -> RGB { RGB(hex: dark ? "98989D" : "6E6E73") }
    public static func primaryText(dark: Bool) -> RGB { RGB(hex: dark ? "F5F5F7" : "1D1D1F") }
    public static func popoverBackground(dark: Bool) -> RGB { RGB(hex: dark ? "262626" : "FCFCFC") }
    /// The stale notice box.
    public static func noticeBox(dark: Bool) -> RGB { RGB(hex: dark ? "333333" : "F0F0F0") }

    /// Ahead sits 60% of the way from neutral to crimson.
    public static let aheadMix = 0.6

    /// One pace color per view: words, status dot, today bar fill, menu bar dot.
    public static func pace(_ s: PaceState, dark: Bool) -> RGB {
        let e = ends(dark: dark)
        switch s {
        case .behind: return e.blue
        case .onPace: return e.neutral
        case .ahead: return mix(e.neutral, e.crimson, aheadMix)
        case .farAhead: return e.crimson
        }
    }

    /// Where an over day reaches full crimson: 1.5x the share (50% over budget).
    public static let crimsonAt = 1.5

    /// A bar's color from its height: neutral at the even-share line, full crimson at 1.5x the
    /// line (and above), blue at the 2 pt minimum. Heights share one dollar scale, so the ratio
    /// of heights is the ratio of spend to the share.
    public static func bar(height h: Double, line: Double, dark: Bool) -> RGB {
        let e = ends(dark: dark)
        let low = Heights.minimum
        let hh = h
        if hh >= line {
            let span = line * (crimsonAt - 1)
            return mix(e.neutral, e.crimson, span > 0 ? min(1, (hh - line) / span) : 1)
        }
        let span = line - low
        return mix(e.neutral, e.blue, span > 0 ? min(1, (line - hh) / span) : 1)
    }

    // MARK: OKLab

    static func lin(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    static func unlin(_ x: Double) -> Double { x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055 }

    static func lab(_ c: RGB) -> (Double, Double, Double) {
        let r = lin(Double(c.r) / 255), g = lin(Double(c.g) / 255), b = lin(Double(c.b) / 255)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func rgb(_ L: Double, _ A: Double, _ B: Double) -> RGB {
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        let v = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                 -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                 -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
        let c = v.map { Int((min(1, max(0, unlin($0))) * 255).rounded(.toNearestOrEven)) }
        return RGB(c[0], c[1], c[2])
    }

    public static func mix(_ a: RGB, _ b: RGB, _ u: Double) -> RGB {
        let p = lab(a), q = lab(b)
        return rgb(p.0 + (q.0 - p.0) * u, p.1 + (q.1 - p.1) * u, p.2 + (q.2 - p.2) * u)
    }
}
