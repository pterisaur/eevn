import AppKit
import SwiftUI
import TaktiCore

/// The chrome every Eevn window shares, System Settings style: a full-size content view under
/// a transparent title bar, so a sidebar runs the full height under the traffic lights and the
/// content side's title area is the content background, with no band and no divider. The
/// title shows centered, from the SwiftUI view (title bridging only: a SwiftUI toolbar would
/// draw the band back).
@MainActor
enum WindowChrome {
    static func configure(_ w: NSWindow, title: String) {
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .visible
        w.toolbarStyle = .automatic
        w.toolbar = nil
        w.title = title
        w.isMovableByWindowBackground = false
        w.isReleasedWhenClosed = false
    }

    /// A hosting controller that passes the view's title to the window, and nothing else.
    static func host<V: View>(_ view: V) -> NSHostingController<V> {
        let hc = NSHostingController(rootView: view)
        hc.sceneBridgingOptions = [.title]
        return hc
    }

    /// The title bar's height in the content (full-size content view): 28 pt on macOS 14 to 26.
    static let titleBar: CGFloat = 28
    /// From the title bar to the first line of the This month and This week windows.
    static let contentTop: CGFloat = 32
}

/// Opens the Settings window (980 by 610 pt, sidebar General, Pacing, Days off, Appearance)
/// and brings it in front, as DetailsFront does for This month.
@MainActor
enum SettingsFront {
    static let id = "settings"
    private static var made: NSWindow?

    static func window() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == id && $0.isVisible }
    }

    static func show(model: AppModel, section: SettingsSection? = nil) {
        DetailsFront.note("settings: show")
        DetailsFront.closePanel?()
        let w: NSWindow
        if let m = made {
            w = m
            if let s = section { SettingsRoute.shared.section = s }
        } else {
            if let s = section { SettingsRoute.shared.section = s }
            w = make(model: model)
            made = w
        }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        for delay in [0.0, 0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard w.isVisible else { return }
                w.orderFrontRegardless()
                w.makeKey()
            }
        }
    }

    private static func make(model: AppModel) -> NSWindow {
        let hc = WindowChrome.host(SettingsView(model: model, route: SettingsRoute.shared))
        let w = NSWindow(contentViewController: hc)
        w.identifier = NSUserInterfaceItemIdentifier(id)
        WindowChrome.configure(w, title: SettingsRoute.shared.section.title)
        w.setContentSize(NSSize(width: 980, height: 610))
        let restored = w.setFrameUsingName("TaktiSettings")
        if !restored || !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(w.frame).width > 200 }) { w.center() }
        if Env.all["TAKTI_SMOKE"] != "1" { w.setFrameAutosaveName("TaktiSettings") }
        return w
    }
}

/// Which Settings pane is showing, shared so a second "open Settings at Days off" reaches the
/// window that is already open.
@MainActor
final class SettingsRoute: ObservableObject {
    static let shared = SettingsRoute(LaunchCheck.settingsSection)
    @Published var section: SettingsSection
    init(_ s: SettingsSection) { section = s }
}

/// The Settings gear: a 24 by 24 pt push button with the gearshape symbol. Command-comma
/// presses it while its window or the menu bar panel is key.
struct GearButton: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette

    var body: some View {
        let t = Theme(scheme, palette)
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(t.primary)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(t.buttonFill))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(t.buttonStroke, lineWidth: 0.5))
                .contentShape(Rectangle())
                .hoverFill(cornerRadius: 6)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(",", modifiers: .command)
        .help("Settings\u{2026}")
        .accessibilityLabel("Settings")
    }
}

/// The changelog, as a sheet over Settings (opened from "Changelog…" at the bottom of
/// General): the last change with Undo, the table, a note, and Done.
struct ChangelogSheet: View {
    @ObservedObject var model: AppModel
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Changelog").font(.system(size: 13, weight: .semibold))
            HStack {
                if let u = model.undoable {
                    Text("Last change: \(u.change), from \(Self.who(u.source))").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("Nothing to undo.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Undo") { model.undo() }.disabled(model.undoable == nil)
            }
            ChangesTable(changes: Array(model.changes.reversed()), undone: Set(model.changes.compactMap(\.undoes)))
                .frame(minHeight: 200, maxHeight: 330)
            Text("Changes from the app, the eevn command and Claude all land here. Undo steps back one change at a time.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 760)
    }

    /// The table's Who column: "App", "Claude", "eevn command".
    static func column(_ source: String) -> String {
        switch source {
        case "app": return "App"
        case "cli": return "\(Brand.cliName) command"
        case "claude": return "Claude"
        default: return source
        }
    }

    /// "the app", "Claude", "the eevn command" for the log's sources.
    static func who(_ source: String) -> String {
        switch source {
        case "app": return "the app"
        case "cli": return "the \(Brand.cliName) command"
        case "claude": return "Claude"
        default: return source
        }
    }
}
