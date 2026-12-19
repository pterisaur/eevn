import AppKit
import PaceCore
import SwiftUI
import TaktiCore

/// The Settings tab's sections, in the sidebar's order, each with its SF Symbol. Four panes
/// (the owner approved, 2026-12-17): General (with Connection), Pacing (work hours and
/// pacing), Budget (cap and alerts) and Appearance.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, pacing, daysOff, appearance

    var id: String { rawValue }

    /// A section by name, older names included (workHours, alerts, cap, budget, connection).
    static func named(_ raw: String) -> SettingsSection? {
        switch raw {
        case "workHours", "alerts", "cap", "budget": return .pacing
        case "connection": return .general
        default: return SettingsSection(rawValue: raw)
        }
    }

    var title: String {
        switch self {
        case .general: return "General"
        case .pacing: return "Pacing"
        case .daysOff: return "Days off"
        case .appearance: return "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .pacing: return "metronome"
        case .daysOff: return "calendar"
        case .appearance: return "paintpalette"
        }
    }
}

/// The Settings sidebar, System Settings style: the selected section in the approved indigo (`Selection`),
/// a hover fill on every item.
struct SettingsSidebar: View {
    @Binding var selection: SettingsSection
    @State private var hovered: SettingsSection?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsSection.allCases) { s in
                let on = s == selection
                Button { selection = s } label: {
                    HStack(spacing: 8) {
                        Image(systemName: s.symbol)
                            .font(.system(size: 12))
                            .frame(width: 16)
                            .foregroundStyle(on ? Color.white : Color.secondary)
                        Text(s.title).font(.system(size: 13))
                            .foregroundStyle(on ? Color.white : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(
                        on ? Selection.fill(dark: scheme == .dark) : (hovered == s ? Color.primary.opacity(0.08) : Color.clear)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? s : (hovered == s ? nil : hovered) }
                .accessibilityLabel(s.title)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 48)
    }
}

/// The approved frames' fixed indigo for selection (sampled from docs/settings/appearance.png
/// on the palette-review branch, 2026-12-16), used instead of the system accent: the selected
/// sidebar row, tile rings, the checkmark and radio buttons.
enum Selection {
    /// Rings, checkmarks and radio buttons: 3D54AE light, 9DAFFF dark.
    static func color(dark: Bool) -> Color { Color(hex: dark ? 0x9DAFFF : 0x3D54AE) }
    /// The selected sidebar row behind white text: 3D54AE light, 5D72D2 dark.
    static func fill(dark: Bool) -> Color { Color(hex: dark ? 0x5D72D2 : 0x3D54AE) }
}

/// Settings > Appearance (approved design, docs/settings/appearance.png on the palette-review
/// branch): palette and menu bar icon. The app icon is not a setting: it follows the palette
/// (`AppIcon`). No color or shape name, and no "Default" marker, shows on screen; the names and
/// which choice is the default are in VoiceOver labels only.
struct AppearancePane: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var hover: String?

    var s: TaktiCore.Settings { model.settings }
    var dark: Bool { scheme == .dark }
    var accent: Color { Selection.color(dark: dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            section("Palette") { paletteBox }
            section("Menu bar icon") { menuBarBox }
        }
        .coordinateSpace(name: TileFrames.space)
        .onPreferenceChange(TileFrameKey.self) { v in
            MainActor.assumeIsolated { if LaunchCheck.testRun { TileFrames.frames = v } }
        }
    }

    // MARK: Boxes

    func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            VStack(alignment: .leading, spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 8).fill(WindowColors.group(dark)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: dark ? 0x3A3A3C : 0xDCDCDC), lineWidth: 0.5))
        }
    }

    func heading(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13, weight: .medium))
            if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    func tileBackground(selected: Bool, hovered: Bool) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(hovered && !selected ? Color.primary.opacity(dark ? 0.08 : 0.05) : Color(hex: dark ? 0x2C2C2E : 0xFFFFFF))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                selected ? accent : Color(hex: dark ? 0x3A3A3C : 0xE2E2E2), lineWidth: selected ? 2 : 0.5))
    }

    /// The selected tile's checkmark. Its 13 pt slot is laid out on every tile, so selecting one
    /// never changes a tile's size or moves what is inside.
    func check(_ selected: Bool) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
            .foregroundStyle(Color.white, accent)
            .frame(width: 13, height: 13)
            .opacity(selected ? 1 : 0)
            .accessibilityHidden(true)
    }

    // MARK: Palette

    var paletteBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Colors", "Used for pace in the popover, the menu bar mark, the app icon and the chat line. Under, middle and over.")
            // The cards, and beside them a live preview of the bars in the hovered (or chosen)
            // palette. Beside, not below, so Appearance still fits without scrolling.
            HStack(alignment: .bottom, spacing: 18) {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(0..<3, id: \.self) { row in
                        GridRow {
                            ForEach(Palette.schemes[(row * 3)..<(row * 3 + 3)]) { p in paletteTile(p) }
                        }
                    }
                }
                // Labeled "Preview", like the menu bar preview below.
                VStack(alignment: .leading, spacing: 8) {
                    heading("Preview", nil)
                    PalettePreview(palette: previewPalette)
                }
            }
        }
        .padding(14)
    }

    /// The hovered card's palette, else the chosen one.
    var previewPalette: PaletteScheme {
        if let h = hover, h.hasPrefix("palette:") { return Palette.scheme(String(h.dropFirst(8))) }
        return s.scheme
    }

    func gradient(_ p: PaletteScheme) -> LinearGradient {
        let e = p.ends(dark: dark)
        let stops = (0...12).map { i -> Gradient.Stop in
            let u = Double(i) / 12
            let c = u < 0.5 ? Palette.mix(e.blue, e.neutral, u * 2) : Palette.mix(e.neutral, e.crimson, (u - 0.5) * 2)
            return .init(color: Color(c), location: u)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    func paletteTile(_ p: PaletteScheme) -> some View {
        let selected = s.scheme.id == p.id
        let isDefault = p.id == Palette.schemes[0].id
        let key = "palette:\(p.id)"
        return Button {
            guard !selected else { return }
            model.change(isDefault ? "palette set to the default" : "palette changed") { $0.palette = isDefault ? nil : p.id }
        } label: {
            // The checkmark's slot is always reserved, so every card keeps one size selected or not.
            HStack(spacing: 10) {
                // 32 pt cards with a 12 pt bar, as on the approved Appearance image.
                Capsule().fill(gradient(p)).frame(height: 12)
                check(selected)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(tileBackground(selected: selected, hovered: hover == key))
            .contentShape(Rectangle())
            .recordsTileFrame(key)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? key : (hover == key ? nil : hover) }
        .accessibilityLabel(isDefault ? "\(p.name), default" : p.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Menu bar icon

    var shape: MenuBarImage.Glyph { MenuBarImage.glyph(s) }
    var paletteColors: Bool { MenuBarMarkState.usesPaletteColors(s.menuBarColor) }

    var menuBarBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                heading("Shape", nil)
                HStack(spacing: 10) {
                    ForEach(MenuBarImage.Glyph.allCases, id: \.self) { g in shapeTile(g) }
                }
            }
            .padding(14)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                heading("Color", nil)
                HStack(spacing: 24) {
                    inlineRadio("Palette colors", on: paletteColors) {
                        model.change("menu bar icon in palette colors") { $0.menuBarColor = "palette" }
                    }
                    inlineRadio("Black and white", on: !paletteColors) {
                        model.change("menu bar icon in black and white") { $0.menuBarColor = "mono" }
                    }
                }
            }
            .padding(14)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                heading("Preview", "Updates as you choose. Shown on pace.")
                MenuBarStrip(glyph: shape, settings: s)
            }
            .padding(14)
        }
    }

    func shapeTile(_ g: MenuBarImage.Glyph) -> some View {
        let selected = g == shape
        let key = "shape:\(g.rawValue)"
        return Button {
            guard !selected else { return }
            model.change("menu bar shape changed") { $0.menuBarMark = g.rawValue }
        } label: {
            HStack(spacing: 8) {
                // Directly on the tile, as on the menu bar: no pill behind the item.
                MenuBarItemView(glyph: g, settings: s, state: .onPace)
                check(selected)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(tileBackground(selected: selected, hovered: hover == key))
            .contentShape(Rectangle())
            .recordsTileFrame(key)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? key : (hover == key ? nil : hover) }
        .accessibilityLabel(g == .bars ? "\(g.name), default" : g.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    func inlineRadio(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Radio(on: on)
                Text(title).font(.system(size: 13))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Test runs only: the laid-out frame of every Appearance tile (palette cards and menu bar
/// shapes), by key, for the snapshot's same-size check (`Snapshot.tileCheck`).
@MainActor
enum TileFrames {
    static let space = "appearance"
    static var frames: [String: CGRect] = [:]
}

struct TileFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func recordsTileFrame(_ key: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: TileFrameKey.self, value: [key: g.frame(in: .named(TileFrames.space))])
        })
    }
}

/// A radio button: an accent disc with a white center when on, a hairline ring when off.
struct Radio: View {
    let on: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if on {
                Circle().fill(Selection.color(dark: scheme == .dark))
                Circle().fill(Color.white).frame(width: 6, height: 6)
            } else {
                Circle().fill(Color(hex: scheme == .dark ? 0x1E1E1E : 0xFFFFFF))
                Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
            }
        }
        .frame(width: 16, height: 16)
    }
}

/// The menu bar item as the menu bar draws it: the mark, then the amount.
struct MenuBarItemView: View {
    let glyph: MenuBarImage.Glyph
    let settings: TaktiCore.Settings
    let state: MenuBarMarkState
    var amount = "$217"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let color = MenuBarMarkState.usesPaletteColors(settings.menuBarColor)
        let text = dark ? NSColor.white : NSColor.black
        let tint = color ? NSColor(settings.scheme.pace(MenuBarImage.paceFor(state), dark: dark)) : text
        let img = MenuBarImage.image(glyph, state, tint: tint, paleInk: text)
        HStack(spacing: 0) {
            Image(nsImage: img)
            Text(amount).font(.system(size: 13).monospacedDigit()).foregroundStyle(Color(nsColor: text))
        }
        .accessibilityHidden(true)
    }
}

/// The preview: a menu bar strip with the item and the clock beside it.
struct MenuBarStrip: View {
    let glyph: MenuBarImage.Glyph
    let settings: TaktiCore.Settings
    @Environment(\.colorScheme) private var scheme

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEE MMM d  h:mm a"
        return f.string(from: d)
    }

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            // Directly on the strip, as on the menu bar: no pill behind the item.
            MenuBarItemView(glyph: glyph, settings: settings, state: .onPace)
            Text(Self.clock(Date())).font(.system(size: 13)).foregroundStyle(dark ? Color.white : Color.black)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: dark ? 0x161616 : 0xEDEDED)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the menu bar item")
    }
}
