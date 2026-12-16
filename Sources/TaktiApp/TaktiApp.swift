import TaktiCore
import PaceCore
import SwiftUI

/// Owns the model and the menu bar panel (PanelController: Takti's own status item and
/// borderless panel, in place of MenuBarExtra's window).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    var panel: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu bar app keeps running with no window open; hiding the panel must not quit it.
        ProcessInfo.processInfo.disableAutomaticTermination("Takti lives in the menu bar")
        // One running copy: a second launch shows the first one and quits. Then, once, an
        // offer to move into Applications (moving relaunches from there).
        if FirstLaunch.handOffToRunningCopy() || FirstLaunch.offerMoveToApplications() {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }
        panel = PanelController(model: model)
        if let item = panel?.item { FirstLaunch.checkIconSoon(item, model: model) }
        PanelCheck.runIfRequested(self)
        // Notification permission is asked once the app is running (not while it starts),
        // and its answer, or the error, is logged and kept in status.json.
        Task { await model.requestNotificationPermission() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening Takti again (from Applications, Spotlight or a second launch) shows the Details
    /// window, or Settings with a note when the menu bar icon can't be seen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let item = panel?.item else { return true }
        if FirstLaunch.iconIsHidden(item) {
            model.hiddenIconNote = FirstLaunch.hiddenNote
            DetailsFront.show(model: model, tab: 2)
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
        // Kept, never inserted: it keeps Takti a menu bar app, so no window opens at launch.
        // Its status item can still come back visible (seen on a Mac upgraded from the build
        // that used it), so PanelController hides any item that is not its own. The Details
        // window is made by DetailsFront, not by a scene here.
        MenuBarExtra(Brand.name, isInserted: .constant(false)) { EmptyView() }

    }
}

/// The menu bar item's icon: a small calm mark drawn as a template image, so macOS gives it
/// the same adaptive color as the amount beside it (no pace tint in the menu bar), then a 4 pt
/// gap before the amount. Before the first reading the mark is drawn at half strength. When
/// the monthly cap is used up, a small crossed-out circle (SF Symbol "circle.slash"), also a
/// template, with the same gap.
enum MenuBarImage {
    /// The candidate marks (none of them fire: the flame went with the old name).
    enum Glyph: CaseIterable {
        /// Three bars of rising height.
        case bars
        /// A pace gauge: a half arc with a needle.
        case gauge
        /// A soft dot inside a ring.
        case ringDot
        /// A half-filled circle, like a quiet moon phase.
        case halfMoon

        var name: String {
            switch self {
            case .bars: return "Bars"
            case .gauge: return "Gauge"
            case .ringDot: return "Dot in ring"
            case .halfMoon: return "Half moon"
            }
        }
    }

    /// The one switch: which mark the menu bar shows.
    static let glyph: Glyph = .bars

    static let gap: CGFloat = 4
    static let size = NSSize(width: 11, height: 16)

    /// The mark in an 11 x 16 pt box with the gap after it. As a template (the menu bar) the
    /// tint only sets the alpha; the glyph sheet passes a real color to compare options.
    static func image(_ g: Glyph, tint: NSColor, template: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: size.width + gap, height: size.height), flipped: true) { _ in
            tint.setFill()
            tint.setStroke()
            switch g {
            case .bars:
                // 2.6 pt bars, 1.6 pt apart, 5, 8 and 11 pt tall on a shared baseline.
                for (i, h) in [5.0, 8.0, 11.0].enumerated() {
                    let r = NSRect(x: 0.5 + Double(i) * 4.2, y: 13.5 - h, width: 2.6, height: h)
                    NSBezierPath(roundedRect: r, xRadius: 0.8, yRadius: 0.8).fill()
                }
            case .gauge:
                let c = NSPoint(x: 5.5, y: 11)
                let arc = NSBezierPath()
                arc.appendArc(withCenter: c, radius: 4.8, startAngle: 180, endAngle: 360, clockwise: false)
                arc.lineWidth = 1.5
                arc.lineCapStyle = .round
                arc.stroke()
                let a = -50.0 * Double.pi / 180
                let needle = NSBezierPath()
                needle.move(to: c)
                needle.line(to: NSPoint(x: c.x + 4.0 * cos(a), y: c.y + 4.0 * sin(a)))
                needle.lineWidth = 1.5
                needle.lineCapStyle = .round
                needle.stroke()
                NSBezierPath(ovalIn: NSRect(x: c.x - 1.3, y: c.y - 1.3, width: 2.6, height: 2.6)).fill()
            case .ringDot:
                let ring = NSBezierPath(ovalIn: NSRect(x: 0.75, y: 3.25, width: 9.5, height: 9.5))
                ring.lineWidth = 1.4
                ring.stroke()
                NSBezierPath(ovalIn: NSRect(x: 3.25, y: 5.75, width: 4.5, height: 4.5)).fill()
            case .halfMoon:
                let r = NSRect(x: 0.75, y: 3.25, width: 9.5, height: 9.5)
                let ring = NSBezierPath(ovalIn: r)
                ring.lineWidth = 1.4
                ring.stroke()
                let half = NSBezierPath()
                half.appendArc(withCenter: NSPoint(x: r.midX, y: r.midY), radius: r.width / 2, startAngle: 90, endAngle: 270, clockwise: false)
                half.close()
                half.fill()
            }
            return true
        }
        img.isTemplate = template
        return img
    }

    /// The crossed-out circle for a used-up cap, as a template with the 4 pt gap.
    static func capUsedImage() -> NSImage {
        let mark = NSImage(systemSymbolName: "circle.slash", accessibilityDescription: "cap used up")?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold)) ?? NSImage(size: NSSize(width: 11, height: 11))
        let img = NSImage(size: NSSize(width: mark.size.width + gap, height: size.height), flipped: false) { _ in
            mark.draw(in: NSRect(x: 0, y: (size.height - mark.size.height) / 2, width: mark.size.width, height: mark.size.height))
            return true
        }
        img.isTemplate = true
        return img
    }

    /// The menu bar mark: always a template image, never pace-tinted.
    static func render(_ st: Status) -> NSImage {
        if st.plan?.capUsedUp == true { return capUsedImage() }
        return image(glyph, tint: NSColor.black.withAlphaComponent(st.reading == nil ? 0.5 : 1), template: true)
    }

    static func accessibility(_ st: Status) -> String {
        if st.plan?.capUsedUp == true { return "Claude budget: monthly cap used up" }
        guard st.reading != nil else { return "Claude budget: no reading yet" }
        return "Claude budget: \(st.menuText) \(st.today?.isWorkday == true ? "left today" : ""), \(st.display.paceLines.first ?? "")"
    }
}
