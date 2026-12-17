import Foundation

/// The app icon: the chosen palette's infinity icon. It is not a setting (the owner,
/// 2026-12-17: no "choose an icon" option). With the default palette nothing is set over the
/// bundle's own icon, so it follows every macOS icon style; any other palette shows its light or
/// dark icon, following the system appearance. A saved icon pick from an earlier build is
/// ignored and cleared at launch. The icons are drawn by design/icon-infinity/draw.py; the app
/// reads them as `<palette id>-<light|dark>[-small].svg` (`fileName`).
public struct AppIconChoice: Equatable, Sendable {
    /// The palette whose colors the icon uses.
    public let paletteID: String
    /// The dark tile (true) or the light tile.
    public let dark: Bool

    public init(paletteID: String, dark: Bool) {
        self.paletteID = paletteID
        self.dark = dark
    }

    /// The icon's id: "blue-purple-red-light".
    public var id: String { "\(paletteID)-\(dark ? "dark" : "light")" }

    /// The icon file's name, without the folder. The small version (solid, for 16 and 32 px)
    /// adds "-small".
    public func fileName(small: Bool = false) -> String { "\(id)\(small ? "-small" : "").svg" }

    /// The VoiceOver label: the palette's name and the tile, as in "Blue, purple, red, light".
    /// No name shows on screen.
    public var accessibilityLabel: String {
        "\(Palette.scheme(paletteID).name), \(dark ? "dark" : "light")"
    }

    /// Every palette's icon, light then dark (18): the files bundle.sh ships.
    public static let all: [AppIconChoice] =
        [false, true].flatMap { d in Palette.schemes.map { AppIconChoice(paletteID: $0.id, dark: d) } }

    /// The icon the bundle itself carries (AppIcon.icns and the Icon Composer icon in
    /// Assets.car): the default palette. Only the bundle's own icon follows the system's Icon and
    /// widget style (Default, Dark, Clear, Tinted).
    public static let bundleDefault = AppIconChoice(paletteID: "blue-purple-red", dark: false)

    /// True for the default palette: nothing is set over the bundle's own icon, so it keeps
    /// following the system's icon style. Any other palette is a fixed image, light or dark only.
    public static func usesBundleIcon(palette: String?) -> Bool {
        Palette.scheme(palette).id == bundleDefault.paletteID
    }

    /// The icon to show: the palette's own icon on the tile for the current appearance.
    public static func resolve(palette: String?, darkAppearance: Bool) -> AppIconChoice {
        AppIconChoice(paletteID: Palette.scheme(palette).id, dark: darkAppearance)
    }
}
