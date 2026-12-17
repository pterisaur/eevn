import Foundation

/// Settings > Appearance > App icon. "Match palette" (the default) shows the chosen palette's
/// infinity icon on the light or dark tile, following the system appearance. "Choose an icon"
/// keeps one of the 18 icons (nine palettes, each on the light and the dark tile) whatever the
/// palette and the appearance. The icons are drawn by design/icon-infinity/draw.py; the app
/// reads them as `<palette id>-<light|dark>[-small].svg` (`fileName`). The monochrome icon is
/// not a choice: the approved Appearance design shows only the 18.
public struct AppIconChoice: Equatable, Sendable {
    /// The palette whose colors the icon uses.
    public let paletteID: String
    /// The dark tile (true) or the light tile.
    public let dark: Bool

    public init(paletteID: String, dark: Bool) {
        self.paletteID = paletteID
        self.dark = dark
    }

    /// The saved value for "Match palette".
    public static let match = "match"

    /// The id saved for a chosen icon: "blue-purple-red-light".
    public var id: String { "\(paletteID)-\(dark ? "dark" : "light")" }

    /// The icon file's name, without the folder. The small version (solid, for 16 and 32 px)
    /// adds "-small".
    public func fileName(small: Bool = false) -> String { "\(id)\(small ? "-small" : "").svg" }

    /// The VoiceOver label: the palette's name and the tile, as in "Blue, purple, red, light".
    /// No name shows on screen.
    public var accessibilityLabel: String {
        "\(Palette.scheme(paletteID).name), \(dark ? "dark" : "light")"
    }

    /// The 18 icons in the picker's order: the nine palettes on the light tile, then on the dark.
    public static let all: [AppIconChoice] =
        [false, true].flatMap { d in Palette.schemes.map { AppIconChoice(paletteID: $0.id, dark: d) } }

    /// A chosen icon from its saved id; nil for "match", nil, or anything unknown (which then
    /// matches the palette). Old tan and teal palette ids still read.
    public static func chosen(_ saved: String?) -> AppIconChoice? {
        guard let s = saved, s != match else { return nil }
        for (suffix, d) in [("-light", false), ("-dark", true)] where s.hasSuffix(suffix) {
            let raw = String(s.dropLast(suffix.count))
            let id = Palette.schemeAliases[raw] ?? raw
            if Palette.schemes.contains(where: { $0.id == id }) { return AppIconChoice(paletteID: id, dark: d) }
        }
        return nil
    }

    /// Whether the saved value means "Match palette".
    public static func matchesPalette(_ saved: String?) -> Bool { chosen(saved) == nil }

    /// The icon the bundle itself carries (AppIcon.icns and the Icon Composer icon in
    /// Assets.car): the default palette. Only the bundle's own icon follows the system's Icon and
    /// widget style (Default, Dark, Clear, Tinted).
    public static let bundleDefault = AppIconChoice(paletteID: "blue-purple-red", dark: false)

    /// True when the settings call for the bundle's own icon ("Match palette" with the default
    /// palette): nothing is set over it, so it keeps following the system's icon style. Any
    /// other choice is a fixed image set on the app, light or dark only.
    public static func usesBundleIcon(saved: String?, palette: String?) -> Bool {
        matchesPalette(saved) && Palette.scheme(palette).id == bundleDefault.paletteID
    }

    /// The icon to show: the chosen one, or with "Match palette" the palette's own icon on the
    /// tile for the current appearance.
    public static func resolve(saved: String?, palette: String?, darkAppearance: Bool) -> AppIconChoice {
        if let c = chosen(saved) { return c }
        return AppIconChoice(paletteID: Palette.scheme(palette).id, dark: darkAppearance)
    }
}
