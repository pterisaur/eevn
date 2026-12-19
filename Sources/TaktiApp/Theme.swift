import AppKit
import CoreText
import TaktiCore
import PaceCore
import SwiftUI

extension Color {
    init(_ c: RGB) {
        self.init(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Window and group backgrounds, as macOS System Settings draws them (Figma Background/Window
/// and Background/Group). Light: the window is lighter than its grouped cards. Dark: the cards
/// are lighter than the window. Every window uses these: Settings, This month and Changes.
enum WindowColors {
    static func window(_ dark: Bool) -> Color { Color(hex: dark ? 0x1E1E1E : 0xFBFBFB) }
    static func group(_ dark: Bool) -> Color { Color(hex: dark ? 0x2A2A2A : 0xF0F0F0) }
}

extension NSColor {
    convenience init(_ c: RGB) {
        self.init(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
}

/// The popover's colors for one appearance ("Cool to warm B+ vibrant").
struct Theme {
    let dark: Bool

    let palette: PaletteScheme

    /// The palette comes from the environment (`\.palette`), so every view that draws with it
    /// is redrawn the moment the setting changes, not at the next data refresh.
    init(_ scheme: ColorScheme, _ palette: PaletteScheme) { dark = scheme == .dark; self.palette = palette }

    var background: Color { Color(Palette.popoverBackground(dark: dark)) }
    var primary: Color { Color(Palette.primaryText(dark: dark)) }
    var secondary: Color { Color(Palette.secondaryText(dark: dark)) }
    var unspent: Color { Color(Palette.unspent(dark: dark)) }
    var carryStripe: Color { Color(Palette.carryStripe(dark: dark)) }

    /// The carryover fill: the exact unspent gray with 1.5 pt diagonal stripes every 4.5 pt.
    func carryFill() -> some View {
        ZStack { unspent; DiagonalStripes(spacing: 4.5).stroke(carryStripe, lineWidth: 1.5) }.clipped()
    }
    var noticeBox: Color { Color(Palette.noticeBox(dark: dark)) }
    var divider: Color { dark ? Color(hex: 0x3A3A3A) : Color(hex: 0xDCDCDC) }
    /// The macOS separator: black at 10% light, white at 12% dark.
    var separator: Color { dark ? Color.white.opacity(0.12) : Color.black.opacity(0.10) }
    /// Every today indicator (the now tick, its time label, the today dot, today's day number):
    /// the primary label color.
    var todayDot: Color { dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x1D1D1F) }
    var buttonFill: Color { dark ? Color(hex: 0x3A3A3C) : Color.white }
    var buttonStroke: Color { dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10) }

    /// The chosen palette for code outside a view (the glyph sheet), set by AppModel.
    @MainActor static var palette: PaletteScheme = Palette.scheme(nil)

    func pace(_ s: PaceState) -> Color { Color(palette.pace(s, dark: dark)) }
    /// Pace words: the pace color brought to 4.5:1 on the popover.
    func paceText(_ s: PaceState) -> Color { Color(palette.paceText(s, dark: dark)) }

    func bar(height: Double, line: Double) -> Color { Color(palette.bar(height: height, line: line, dark: dark)) }

    /// The legend strip: under, middle on share, over.
    var spectrum: LinearGradient {
        let e = palette.ends(dark: dark)
        let steps = (0...12).map { i -> Gradient.Stop in
            let u = Double(i) / 12
            let c = u < 0.5 ? Palette.mix(e.blue, e.neutral, u * 2) : Palette.mix(e.neutral, e.crimson, (u - 0.5) * 2)
            return .init(color: Color(c), location: u)
        }
        return LinearGradient(stops: steps, startPoint: .leading, endPoint: .trailing)
    }
}

/// Bricolage Grotesque (SIL OFL 1.1) for display text: the variable font from the
/// google/fonts repository, bundled in Contents/Resources/Fonts with its license. The
/// headline uses the SemiBold instance (wght 600, normal width, optical size = point size).
/// The system font is the fallback when no file is found.
enum DisplayFont {
    nonisolated(unsafe) private static var descriptor: CTFontDescriptor?
    nonisolated(unsafe) private static var registered = false

    static let semibold: Double = 600

    static func register() {
        guard !registered else { return }
        registered = true
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("Fonts")) }
        if let dev = Env.all["TAKTI_FONTS"] { dirs.append(URL(fileURLWithPath: dev)) }
        for dir in dirs {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for f in files where ["ttf", "otf"].contains(f.pathExtension.lowercased()) {
                CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
                if let d = (CTFontManagerCreateFontDescriptorsFromURL(f as CFURL) as? [CTFontDescriptor])?.first {
                    descriptor = d
                }
            }
            if descriptor != nil { return }
        }
    }

    /// The SemiBold instance at this size, as a CoreText font.
    static func ctFont(size: CGFloat) -> CTFont? {
        register()
        guard let d = descriptor else { return nil }
        let tag = { (s: String) -> Int in s.unicodeScalars.reduce(0) { ($0 << 8) | Int($1.value) } }
        let variation: [Int: Double] = [tag("wght"): semibold, tag("wdth"): 100, tag("opsz"): Double(size)]
        let attrs = [kCTFontVariationAttribute: variation] as CFDictionary
        let base = CTFontCreateWithFontDescriptor(d, size, nil)
        return CTFontCreateCopyWithAttributes(base, size, nil, CTFontDescriptorCreateWithAttributes(attrs))
    }

    static func font(size: CGFloat) -> Font {
        if let f = ctFont(size: size) { return Font(f).monospacedDigit() }
        return Font.system(size: size, weight: .semibold).monospacedDigit()
    }

    static var isBundled: Bool { register(); return descriptor != nil }
}

/// Thin diagonal lines (bottom left to top right) every 3.5 pt, for the carryover fill.
struct DiagonalStripes: Shape {
    var spacing: CGFloat = 3.5
    func path(in r: CGRect) -> Path {
        var p = Path()
        var x = r.minX - r.height
        while x < r.maxX {
            p.move(to: CGPoint(x: x, y: r.maxY))
            p.addLine(to: CGPoint(x: x + r.height, y: r.minY))
            x += spacing
        }
        return p
    }
}

/// A short, squat caret drawn as a vector: about 8x4 pointing down, 4x8 pointing right.
struct Caret: Shape {
    enum Direction { case down, right, left, up }
    var direction: Direction

    func path(in r: CGRect) -> Path {
        var p = Path()
        switch direction {
        case .down:
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        case .up:
            p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        case .right:
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        case .left:
            p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
        p.closeSubpath()
        return p
    }

    var size: CGSize { direction == .down || direction == .up ? CGSize(width: 8, height: 4) : CGSize(width: 4, height: 8) }
}

/// The popover's flat button: white fill, hairline edge, 12 pt medium.
struct PopoverButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let t = Theme(scheme, palette)
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(t.primary.opacity(enabled ? 1 : 0.4))
            .padding(.horizontal, 10.5)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(t.buttonFill.opacity(configuration.isPressed ? 0.7 : 1)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(t.buttonStroke, lineWidth: 0.5))
            .contentShape(Rectangle())
            .hoverFill(cornerRadius: 6)
    }
}

/// The chosen palette, set at the top of the popover and the Details window from the model's
/// settings. A change reaches every view that reads it at once.
private struct PaletteKey: EnvironmentKey {
    static let defaultValue: PaletteScheme = Palette.scheme(nil)
}

extension EnvironmentValues {
    var palette: PaletteScheme {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
