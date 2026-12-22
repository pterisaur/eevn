import CoreText
import Foundation
import SwiftUI
import TaktiCore

// Drawing shared by the app and the widget extension.

public extension Color {
    init(_ c: RGB) {
        self.init(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Bricolage Grotesque (SIL OFL 1.1) for display text: the variable font from the
/// google/fonts repository, bundled in Contents/Resources/Fonts with its license. The
/// headline uses the SemiBold instance (wght 600, normal width, optical size = point size).
/// The system font is the fallback when no file is found.
public enum DisplayFont {
    nonisolated(unsafe) private static var descriptor: CTFontDescriptor?
    nonisolated(unsafe) private static var registered = false

    public static let semibold: Double = 600

    public static func register() {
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
    public static func ctFont(size: CGFloat) -> CTFont? {
        register()
        guard let d = descriptor else { return nil }
        let tag = { (s: String) -> Int in s.unicodeScalars.reduce(0) { ($0 << 8) | Int($1.value) } }
        let variation: [Int: Double] = [tag("wght"): semibold, tag("wdth"): 100, tag("opsz"): Double(size)]
        let attrs = [kCTFontVariationAttribute: variation] as CFDictionary
        let base = CTFontCreateWithFontDescriptor(d, size, nil)
        return CTFontCreateCopyWithAttributes(base, size, nil, CTFontDescriptorCreateWithAttributes(attrs))
    }

    public static func font(size: CGFloat) -> Font {
        if let f = ctFont(size: size) { return Font(f).monospacedDigit() }
        return Font.system(size: size, weight: .semibold).monospacedDigit()
    }

    public static var isBundled: Bool { register(); return descriptor != nil }
}

/// Thin diagonal lines (bottom left to top right) every 3.5 pt, for the carryover fill.
public struct DiagonalStripes: Shape {
    public var spacing: CGFloat
    public init(spacing: CGFloat = 3.5) { self.spacing = spacing }
    public func path(in r: CGRect) -> Path {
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
