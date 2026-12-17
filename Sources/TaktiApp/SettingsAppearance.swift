import AppKit
import PaceCore
import SwiftUI
import TaktiCore

/// The Settings tab's sections, in the sidebar's order, each with its SF Symbol.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, workHours, pacing, alerts, cap, connection, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .workHours: return "Work hours"
        case .pacing: return "Pacing"
        case .alerts: return "Alerts"
        case .cap: return "Cap"
        case .connection: return "Connection"
        case .appearance: return "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .workHours: return "clock"
        case .pacing: return "speedometer"
        case .alerts: return "bell"
        case .cap: return "gauge.with.needle"
        case .connection: return "antenna.radiowaves.left.and.right"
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
                    .frame(height: 26)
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
        .padding(.top, 12)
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
/// branch): palette, app icon and menu bar icon. No color or shape name shows on screen; the
/// names are VoiceOver labels only.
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
            section("App icon") { iconBox }
            section("Menu bar icon") { menuBarBox }
        }
    }

    // MARK: Boxes

    func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            VStack(alignment: .leading, spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: dark ? 0x2C2C2E : 0xFFFFFF)))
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

    // MARK: Palette

    var paletteBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Colors", "Used for pace in the popover, the menu bar mark, the app icon and the chat line. Under, middle and over.")
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(Palette.schemes[(row * 3)..<(row * 3 + 3)]) { p in paletteTile(p) }
                    }
                }
            }
        }
        .padding(14)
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
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(gradient(p)).frame(height: 10)
                if isDefault || selected {
                    HStack {
                        Text(isDefault ? "Default" : " ").font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                                .foregroundStyle(Color.white, accent)
                        }
                    }
                    .frame(height: 15)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(tileBackground(selected: selected, hovered: hover == key))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? key : (hover == key ? nil : hover) }
        .accessibilityLabel(isDefault ? "\(p.name), default" : p.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: App icon

    var matching: Bool { AppIconChoice.matchesPalette(s.appIcon) }

    var iconBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            radioRow("Match palette", "The icon uses the palette above. Default.", on: matching) {
                model.change("app icon set to match the palette") { $0.appIcon = nil }
            }
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                radioRow("Choose an icon", "Keep one icon whatever the palette.", on: !matching, padded: false) {
                    guard matching else { return }
                    let c = AppIconChoice.resolve(saved: nil, palette: s.palette, darkAppearance: dark)
                    model.change("app icon changed") { $0.appIcon = c.id }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([false, true], id: \.self) { d in
                        HStack(spacing: 8) {
                            ForEach(AppIconChoice.all.filter { $0.dark == d }, id: \.id) { c in iconTile(c) }
                        }
                    }
                }
                .padding(.leading, 22)
                Text("The default icon follows your icon and widget style. Others switch between light and dark only.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(14)
        }
    }

    func iconTile(_ c: AppIconChoice) -> some View {
        let selected = AppIconChoice.chosen(s.appIcon) == c
        let key = "icon:\(c.id)"
        return Button {
            guard !selected else { return }
            model.change("app icon changed") { $0.appIcon = c.id }
        } label: {
            IconThumb(choice: c)
                .frame(width: 44, height: 44)
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 10).fill(hover == key && !selected ? Color.primary.opacity(0.07) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? accent : .clear, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? key : (hover == key ? nil : hover) }
        .accessibilityLabel(c.accessibilityLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    func radioRow(_ title: String, _ detail: String, on: Bool, padded: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Radio(on: on).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                heading(title, detail)
                Spacer(minLength: 0)
            }
            .padding(padded ? 14 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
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
            VStack(spacing: 6) {
                MenuBarItemView(glyph: g, settings: s, state: .onPace)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: dark ? 0x3A3A3C : 0xE9E9EB)))
                if g == .bars { Text("Default").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(tileBackground(selected: selected, hovered: hover == key))
            .contentShape(Rectangle())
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

/// One of the 18 app icons, drawn from its SVG (or a plain tile if the file is missing).
struct IconThumb: View {
    let choice: AppIconChoice

    var body: some View {
        if let img = IconThumb.cache(choice) {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.2))
        }
    }

    @MainActor private static var images: [String: NSImage] = [:]
    @MainActor static func cache(_ c: AppIconChoice) -> NSImage? {
        if let i = images[c.id] { return i }
        let i = AppIcon.file(c.fileName()).flatMap(NSImage.init(contentsOf:))
        images[c.id] = i
        return i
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
            MenuBarItemView(glyph: glyph, settings: settings, state: .onPace)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            Text(Self.clock(Date())).font(.system(size: 13)).foregroundStyle(dark ? Color.white : Color.black)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: dark ? 0x161616 : 0xEDEDED)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the menu bar item")
    }
}
