import XCTest
@testable import TaktiCore
import PaceCore

/// Settings > Appearance: the saved choices (palette, menu bar shape and color), the app icon
/// that follows the palette, and each palette's chat emoji.
final class AppearanceTests: XCTestCase {
    var home: URL!
    var store: SettingsStore!

    override func setUp() {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("takti-appearance-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        store = SettingsStore(paths: Paths(root: home))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    // MARK: Persistence

    func testDefaultsWhenNothingIsSaved() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
        XCTAssertNil(s.palette)
        XCTAssertNil(s.appIcon)
        XCTAssertNil(s.menuBarMark)
        XCTAssertEqual(s.scheme.id, "blue-purple-red")
        // Nothing else appearance-related is written until something is chosen.
        let obj = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(Settings())) as? [String: Any] ?? [:]
        for k in ["palette", "appIcon", "menuBarMark"] { XCTAssertNil(obj[k], k) }
        XCTAssertEqual(obj["menuBarColor"] as? String, "palette")
    }

    /// A new install starts in palette colors and keeps them after its first save. A settings
    /// file from before the choice existed (an update) keeps black and white.
    func testMenuBarColorNewInstallVersusUpdate() throws {
        let fresh = Settings()
        XCTAssertTrue(MenuBarMarkState.usesPaletteColors(fresh.menuBarColor))
        let saved = try JSONDecoder().decode(Settings.self, from: try JSONEncoder().encode(fresh))
        XCTAssertTrue(MenuBarMarkState.usesPaletteColors(saved.menuBarColor))

        let older = try JSONDecoder().decode(Settings.self, from: Data(#"{"dailyHours": 8}"#.utf8))
        XCTAssertFalse(MenuBarMarkState.usesPaletteColors(older.menuBarColor))
        let olderResaved = try JSONDecoder().decode(Settings.self, from: try JSONEncoder().encode(older))
        XCTAssertFalse(MenuBarMarkState.usesPaletteColors(olderResaved.menuBarColor))

        // Through the store: an existing file without the key reads as black and white.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(paths: Paths(root: dir))
        XCTAssertTrue(MenuBarMarkState.usesPaletteColors(store.load().menuBarColor))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: store.paths.settings)
        XCTAssertFalse(MenuBarMarkState.usesPaletteColors(store.load().menuBarColor))
    }

    func testChoicesSurviveSaveAndLoad() throws {
        try store.mutate(source: "test", change: "appearance") {
            $0.palette = "green-yellow-red"
            $0.menuBarMark = "claude"
            $0.menuBarColor = "mono"
        }
        let back = SettingsStore(paths: Paths(root: home)).load()
        XCTAssertEqual(back.palette, "green-yellow-red")
        XCTAssertEqual(back.menuBarMark, "claude")
        XCTAssertEqual(back.menuBarColor, "mono")
        XCTAssertEqual(back.scheme.id, "green-yellow-red")
        XCTAssertFalse(MenuBarMarkState.usesPaletteColors(back.menuBarColor))
    }

    func testAppearanceChangesAreUndoable() throws {
        let ctx = SettingsContext()
        try SettingsControl.set("palette", "green-blue-purple", store: store, source: "test", ctx)
        XCTAssertEqual(store.load().palette, "green-blue-purple")
        _ = try store.undo(source: "test")
        XCTAssertNil(store.load().palette)
    }

    func testChangeLogNamesNoColorOrShape() throws {
        let ctx = SettingsContext()
        let names = Palette.schemes.flatMap { $0.name.lowercased().components(separatedBy: ", ") } + MenuBarMarkState.shapeNames
        for (k, v) in [("palette", "yellow-orange-red"), ("menu-bar-shape", "gauge")] {
            let desc = try SettingsControl.set(k, v, store: store, source: "test", ctx).lowercased()
            for n in Set(names) { XCTAssertFalse(desc.contains(n), "\(k): \(desc) names \(n)") }
        }
    }

    func testBadValuesAreRefused() {
        let ctx = SettingsContext()
        XCTAssertThrowsError(try SettingsControl.set("palette", "pink", store: store, source: "test", ctx))
        // The app icon is not a setting: it follows the palette.
        XCTAssertThrowsError(try SettingsControl.set("app-icon", "blue-purple-red-light", store: store, source: "test", ctx))
        XCTAssertNil(SettingsControl.key("app-icon"))
        XCTAssertFalse(SettingsControl.values(Settings(), ctx).contains { $0.key == "app-icon" })
        XCTAssertThrowsError(try SettingsControl.set("menu-bar-shape", "metronomes", store: store, source: "test", ctx))
        XCTAssertThrowsError(try SettingsControl.set("menu-bar-color", "red", store: store, source: "test", ctx))
    }

    // MARK: App icon

    /// Only the default palette keeps the bundle's own icon (the one that follows Icon and widget
    /// style); every other palette is a fixed image. The icon is not a setting.
    func testOnlyTheDefaultMatchKeepsTheBundleIcon() {
        XCTAssertTrue(AppIconChoice.usesBundleIcon(palette: nil))
        XCTAssertTrue(AppIconChoice.usesBundleIcon(palette: "blue-purple-red"))
        for p in Palette.schemes.dropFirst() {
            XCTAssertFalse(AppIconChoice.usesBundleIcon(palette: p.id), p.id)
        }
        XCTAssertEqual(AppIconChoice.bundleDefault.id, "blue-purple-red-light")
    }

    func testTheIconFollowsThePaletteAndTheAppearance() {
        for scheme in Palette.schemes {
            for dark in [false, true] {
                let c = AppIconChoice.resolve(palette: scheme.id, darkAppearance: dark)
                XCTAssertEqual(c, AppIconChoice(paletteID: scheme.id, dark: dark))
                XCTAssertEqual(c.fileName(), "\(scheme.id)-\(dark ? "dark" : "light").svg")
                XCTAssertEqual(c.fileName(small: true), "\(scheme.id)-\(dark ? "dark" : "light")-small.svg")
            }
        }
        // No palette saved: the default palette's icon.
        XCTAssertEqual(AppIconChoice.resolve(palette: nil, darkAppearance: false).id, "blue-purple-red-light")
        // An old palette id still maps.
        XCTAssertEqual(AppIconChoice.resolve(palette: "teal-tan-red", darkAppearance: true).id, "green-sand-red-dark")
    }

    /// A settings file from an earlier build with an icon pick still loads; the pick is read
    /// (so the app can clear it at launch) and changes nothing about which icon shows.
    func testAnOldIconPickStillLoadsAndIsIgnored() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"appIcon": "yellow-orange-red-dark"}"#.utf8))
        XCTAssertEqual(s.appIcon, "yellow-orange-red-dark")
        XCTAssertTrue(AppIconChoice.usesBundleIcon(palette: s.palette))
    }

    func testEighteenIconFiles() {
        XCTAssertEqual(AppIconChoice.all.count, 18)
        XCTAssertEqual(Set(AppIconChoice.all.map(\.id)).count, 18)
        XCTAssertEqual(AppIconChoice.all.prefix(9).map(\.dark), Array(repeating: false, count: 9))
        XCTAssertEqual(AppIconChoice.all.first?.id, "blue-purple-red-light")
        XCTAssertFalse(AppIconChoice.all.contains { $0.paletteID == "mono" })
        XCTAssertEqual(AppIconChoice(paletteID: "green-yellow-red", dark: true).accessibilityLabel, "Green, yellow, red, dark")
    }

    func testEveryIconFileExists() throws {
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../design/icon-infinity/out").standardized
        for c in AppIconChoice.all {
            for small in [false, true] {
                XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent(c.fileName(small: small)).path), c.fileName(small: small))
            }
        }
    }

    // MARK: Menu bar

    func testMenuBarShapeKeepsOlderChoices() {
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: nil, legacy: nil), "bars")
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: nil, legacy: "claude"), "claude")
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: nil, legacy: "metronome"), "gauge")
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: "none", legacy: "claude"), "none")
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: "metronome", legacy: "claude"), "gauge")
        XCTAssertEqual(MenuBarMarkState.shapeName(setting: "bogus", legacy: "claude"), "claude")
    }

    // MARK: Chat emoji per palette

    func testTodayRowHasThreeColorsMonthRowTwo() {
        for s in Palette.schemes {
            XCTAssertEqual(ChatLine.square(.behind, scheme: s), s.squares.under)
            XCTAssertEqual(ChatLine.square(.onPace, scheme: s), s.squares.neutral)
            XCTAssertEqual(ChatLine.square(.farAhead, scheme: s), s.squares.over)
            XCTAssertEqual(ChatLine.monthCell(ratio: 1.0, scheme: s), s.squares.under)
            XCTAssertEqual(ChatLine.monthCell(ratio: 1.5, scheme: s), s.squares.over)
            XCTAssertEqual(ChatLine.dot(.onPace, month: true, scheme: s), s.dots.behind)
            XCTAssertEqual(ChatLine.dot(.onPace, scheme: s), s.dots.onPace)
            XCTAssertEqual(ChatLine.dot(.ahead, scheme: s), s.dots.ahead)
        }
    }

    func testSandPalettesShowTheFirstColorOnPace() {
        for s in Palette.schemes where Palette.schemeColorNames[s.id]?[1] == "sand" {
            XCTAssertEqual(ChatLine.square(.onPace, scheme: s), ChatLine.square(.behind, scheme: s), s.id)
            XCTAssertEqual(ChatLine.dot(.onPace, scheme: s), ChatLine.dot(.behind, scheme: s), s.id)
        }
        XCTAssertEqual(ChatLine.square(.onPace, scheme: Palette.scheme("green-sand-red")), "\u{1F7E9}")
        XCTAssertEqual(ChatLine.square(.onPace, scheme: Palette.scheme("green-yellow-red")), "\u{1F7E8}")
    }

    func testStatusUsesTheSavedPalette() {
        var s = Settings()
        s.palette = "yellow-orange-red"
        XCTAssertEqual(s.scheme.pace(.farAhead, dark: false).hex, "#C2184A")
        XCTAssertEqual(s.scheme.pace(.behind, dark: false).hex, "#FFC033")
        XCTAssertEqual(s.scheme.pace(.onPace, dark: true).hex, "#FDA63F")
    }
}
