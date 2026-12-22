import TaktiCore
import PaceCore
import SwiftUI

/// Owns the model and the menu bar panel (PanelController: Eevn's own status item and
/// borderless panel, in place of MenuBarExtra's window).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    var panel: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu bar app keeps running with no window open; hiding the panel must not quit it.
        ProcessInfo.processInfo.disableAutomaticTermination("Eevn lives in the menu bar")
        // One running copy: a second launch shows the first one and quits. Then, once, an
        // offer to move into Applications (moving relaunches from there).
        if FirstLaunch.handOffToRunningCopy() || FirstLaunch.offerMoveToApplications() {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }
        panel = PanelController(model: model)
        if let item = panel?.item { FirstLaunch.checkIconSoon(item, model: model) }
        PanelCheck.runIfRequested(self)
        LaunchCheck.runIfRequested(model)
        // Notification permission is asked once the app is running (not while it starts),
        // and its answer, or the error, is logged and kept in status.json.
        Task { await model.requestNotificationPermission() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// eevn://month, sent by a click on a widget: the This month window. macOS starts Eevn first
    /// when it isn't running, and then the link can arrive before the app has finished launching.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == Brand.urlScheme && $0.host == Brand.monthURL.host }) else { return }
        DetailsFront.note("opened from a widget link")
        DetailsFront.closePanel?()
        DispatchQueue.main.async { DetailsFront.show(model: self.model) }
    }

    /// Opening Eevn again (from Applications, Spotlight or a second launch) shows the Details
    /// window, or Settings with a note when the menu bar icon can't be seen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let item = panel?.item else { return true }
        if FirstLaunch.iconIsHidden(item) {
            model.hiddenIconNote = FirstLaunch.hiddenNote
            SettingsFront.show(model: model)
        } else {
            DetailsFront.show(model: model)
        }
        return false
    }
}

@main
struct TaktiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Kept, never inserted: it keeps Eevn a menu bar app, so no window opens at launch.
        // Its status item can still come back visible (seen on a Mac upgraded from the build
        // that used it), so PanelController hides any item that is not its own. The Details
        // window is made by DetailsFront, not by a scene here.
        MenuBarExtra(Brand.name, isInserted: .constant(false)) { EmptyView() }

    }
}

/// The menu bar item's icon, then a 4 pt gap before the amount. Four choices: bars (the
/// default when none is saved), gauge, the Claude logo, or none. Bars and gauge show the pace: bars
/// light 1 of 3 when ahead (far ahead too), 2 on pace, 3 behind and none when out of budget,
/// the rest solid in a pale tint of the text color; the gauge's ring, like the bars, shows the headroom
/// left, filled clockwise from the top: full behind, 67% on pace, 33% ahead and 15% far ahead, the rest pale tint. Out
/// of budget the gauge is an empty pale ring; the Claude logo and none never change. Drawn as a template
/// image (macOS gives it the amount's color; "lit" is solid, the rest pale tint) or, in color mode,
/// in the pace color. In black and white it is always full strength; in color mode it is half strength before the first reading.
enum MenuBarImage {
    enum Glyph: String, CaseIterable {
        /// Three bars of rising height.
        case bars
        /// A ring gauge showing the headroom left (full behind, emptying as pace runs ahead).
        case gauge
        /// The Claude logo, traced from Claude.app's own vector (see ClaudeSpark.swift).
        case claudeSpark = "claude"
        /// No mark: the amount alone.
        case none

        var name: String {
            switch self {
            case .bars: return "Bars"
            case .gauge: return "Gauge"
            case .claudeSpark: return "Claude logo"
            case .none: return "None"
            }
        }
    }

    /// What the bars, gauge and logo show (TaktiCore, where it is tested).
    typealias MarkState = MenuBarMarkState

    static func markState(_ st: Status) -> MarkState { MarkState.of(st) }

    /// The one switch: which mark the menu bar shows. Bars unless a choice was
    /// saved, e.g. `defaults write com.pterisaur.takti menuBarMark bars` (or `gauge`, `claude`, `none`).
    static var glyph: Glyph {
        Glyph(rawValue: MenuBarMarkState.shapeName(saved: Prefs.defaults.string(forKey: "menuBarMark"))) ?? .bars
    }

    /// The space drawn after the mark. With the amount's own side bearing (about half a point
    /// before the "$") it leaves 6 pt between the mark's visible edge and the first glyph, for
    /// every shape (the owner, 2026-12-17: 6 to 8 px; measured 12 px in a 2x render).
    static let gap: CGFloat = 5.5
    /// Bars and gauge: 15 pt, the Claude logo's drawn size (its 16 pt box holds about 15 pt of
    /// drawing), so all three marks look the same size beside the amount.
    static let size = NSSize(width: 15, height: 16)
    /// The gauge sits in a 16 by 16 box, its 15 pt ring centered (0.5 pt clear on every side).
    static let gaugeSide: CGFloat = 16
    /// The logo's box: 16 pt (whole points, so it stays sharp at 1x), close to CodexBar's
    /// Claude mark.
    static let sparkSide: CGFloat = 16
    /// The pale tint's strength: unlit bars and the gauge's unfilled ring.
    static let paleAlpha = CGFloat(MenuBarMarkState.paleAlpha)

    static func width(_ g: Glyph) -> CGFloat {
        switch g {
        case .claudeSpark: return sparkSide
        case .none: return 0
        case .gauge: return gaugeSide
        default: return size.width
        }
    }

    /// The mark in a 16 pt tall box with the gap after it (an empty image for none). As a
    /// template (the menu bar) the tint only sets the alpha; color mode and the glyph sheet
    /// pass the pace color. Unlit parts are `paleInk` (the text color; default the tint) at
    /// `paleAlpha`, so a pale sand or gold never vanishes on a light menu bar.
    static func image(_ g: Glyph, _ state: MarkState = .onPace, tint: NSColor, paleInk: NSColor? = nil, template: Bool = false) -> NSImage {
        if g == .none {
            let img = NSImage(size: NSSize(width: 0, height: size.height))
            img.isTemplate = template
            return img
        }
        let base = paleInk ?? tint
        let faint = base.withAlphaComponent(base.alphaComponent * paleAlpha)
        let img = NSImage(size: NSSize(width: width(g) + gap, height: size.height), flipped: true) { _ in
            switch g {
            case .claudeSpark:
                tint.setFill()
                ClaudeSpark.path(in: NSRect(x: 0, y: (size.height - sparkSide) / 2, width: sparkSide, height: sparkSide)).fill()
            case .bars:
                // 3.5 pt bars, 2 pt apart, 7, 11 and 15 pt tall on a shared baseline (the
                // earlier 11 pt bars scaled up; whole pixels at 2x). Lit bars are the tint; the
                // rest are solid pale tint, never outlines.
                for (i, h) in [7.0, 11.0, 15.0].enumerated() {
                    let r = NSRect(x: 0.5 + Double(i) * 5.5, y: 15.5 - h, width: 3.5, height: h)
                    (i < state.litBars ? tint : faint).setFill()
                    NSBezierPath(roundedRect: r, xRadius: 1.1, yRadius: 1.1).fill()
                }
            case .gauge:
                // A 15 pt ring (3 pt band, the earlier 11 pt ring's proportion) on the bars'
                // 15.5 pt baseline. The filled share runs clockwise from the top in the tint;
                // the rest is solid pale tint, never an outline. Solid, not segmented: at 1x the
                // segment gaps fall under a pixel.
                let lw = 3.0, r = (15 - lw) / 2
                let c = NSPoint(x: gaugeSide / 2, y: 15.5 - 7.5)
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                ring.lineWidth = lw
                faint.setStroke()
                ring.stroke()
                if state.ringFill > 0 {
                    // Flipped view: -90 is the top, and increasing angles run clockwise.
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: c, radius: r, startAngle: -90, endAngle: -90 + 360 * state.ringFill, clockwise: false)
                    arc.lineWidth = lw
                    arc.lineCapStyle = .butt
                    tint.setStroke()
                    arc.stroke()
                }
            case .none:
                break
            }
            return true
        }
        img.isTemplate = template
        return img
    }

    /// The shape for the settings: Settings > Appearance, else the older `menuBarMark` default.
    static func glyph(_ s: TaktiCore.Settings) -> Glyph {
        Glyph(rawValue: MenuBarMarkState.shapeName(setting: s.menuBarMark, legacy: Prefs.defaults.string(forKey: "menuBarMark"))) ?? .bars
    }

    /// The pace color the mark takes in color mode (out of budget and the logo: far ahead).
    static func paceFor(_ state: MarkState) -> PaceState {
        switch state {
        case .behind: return .behind
        case .onPace: return .onPace
        case .ahead: return .ahead
        case .farAhead, .out: return .farAhead
        }
    }

    /// The menu bar mark: a template image in black and white (macOS colors it like the amount),
    /// or in color mode the palette's pace color with unlit parts a pale tint of the menu bar's
    /// text color (white on a dark menu bar, black on a light one).
    static func render(_ st: Status, settings s: TaktiCore.Settings, dark: Bool) -> NSImage {
        let g = glyph(s)
        let state = markState(st)
        // Black and white: a template, so macOS tints it like the other menu bar icons and the
        // amount (white on dark, black on light). Only unlit parts use the pale tint.
        let mono = !MenuBarMarkState.usesPaletteColors(s.menuBarColor)
        // No reading yet (first run): the whole mark in the unlit color, logo included, since
        // there is no pace to show.
        if st.reading == nil {
            let ink = mono ? NSColor.black : (dark ? NSColor.white : NSColor.black.withAlphaComponent(0.85))
            let pale = ink.withAlphaComponent(ink.alphaComponent * paleAlpha)
            return image(g, .out, tint: pale, paleInk: ink, template: mono)
        }
        guard !mono else {
            return image(g, state, tint: .black, template: true)
        }
        let text = dark ? NSColor.white : NSColor.black
        let tint = NSColor(s.scheme.pace(paceFor(state), dark: dark))
        return image(g, state, tint: tint, paleInk: text.withAlphaComponent(dark ? 1 : 0.85), template: false)
    }

    static func accessibility(_ st: Status) -> String {
        if st.plan?.isWeekly == true {
            if st.plan?.capUsedUp == true { return "Claude limit: weekly limit used up" }
            return "Claude limit: " + ([st.display.headline] + st.display.paceLines.prefix(1)).joined(separator: ", ")
        }
        if st.plan?.capUsedUp == true { return "Claude budget: monthly cap used up" }
        guard st.reading != nil else { return "Claude budget: no reading yet" }
        return "Claude budget: \(st.menuText) \(st.today?.isWorkday == true ? "left today" : ""), \(st.display.paceLines.first ?? "")"
    }
}
