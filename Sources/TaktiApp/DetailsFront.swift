import AppKit
import os
import SwiftUI
import TaktiCore

/// Opens the Details window (its Settings tab included) and brings it in front. The window is
/// AppKit's own, made here, not a SwiftUI scene, so opening it does not depend on SwiftUI
/// finding a scene for a view that lives in an AppKit panel. The toolbar and title still come
/// from the SwiftUI view. The panel never activates Takti, and since macOS 14 an app that is
/// not active may not take focus on its own, so the window is also ordered to the front
/// directly, then made key.
///
/// Every step is logged ("Takti: details ...", subsystem com.pterisaur.takti, category
/// details) and kept in `trace`, which the panel self-check copies into panel.txt.
@MainActor
enum DetailsFront {
    static let id = "details"
    private static var made: NSWindow?
    private static let log = Logger(subsystem: Brand.bundleID, category: "details")
    /// The steps taken since launch, newest last (no user data).
    private(set) static var trace: [String] = []
    /// How many times the panel's Details button ran its action.
    private(set) static var buttonPresses = 0

    static func note(_ s: String) {
        trace.append(s)
        if trace.count > 60 { trace.removeFirst(trace.count - 60) }
        log.notice("Takti: details \(s, privacy: .public)")
    }

    static func window() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(id) == true && $0.isVisible }
    }

    /// Set by PanelController: closes the menu bar panel.
    static var closePanel: (() -> Void)?

    /// The panel's Details button: closes the panel, then shows Details.
    static func buttonPressed(model: AppModel) {
        buttonPresses += 1
        note("button pressed (\(buttonPresses))")
        closePanel?()
        show(model: model)
    }

    static func show(model: AppModel, tab: Int = 0) {
        note("show: start, window \(made == nil ? "not made yet" : "already made"), app active \(NSApp.isActive)")
        let w: NSWindow
        if let m = made {
            w = m
        } else {
            w = make(model: model, tab: tab)
            made = w
        }
        NSApp.activate()
        note("show: asked to activate, app active \(NSApp.isActive)")
        w.makeKeyAndOrderFront(nil)
        note("show: ordered front, visible \(w.isVisible), key \(w.isKeyWindow), frame \(Self.describe(w.frame)), screen \(w.screen.map { Self.describe($0.frame) } ?? "none")")
        for delay in [0.0, 0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard w.isVisible else {
                    note("show: +\(delay)s window not visible")
                    return
                }
                w.orderFrontRegardless()
                w.makeKey()
                note("show: +\(delay)s visible, key \(w.isKeyWindow), app active \(NSApp.isActive)")
            }
        }
    }

    private static func make(model: AppModel, tab: Int) -> NSWindow {
        note("make: building the window")
        let hc = NSHostingController(rootView: DetailsWindow(model: model, tab: tab))
        hc.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: hc)
        w.identifier = NSUserInterfaceItemIdentifier(id)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.toolbarStyle = .unified
        w.titleVisibility = .hidden
        w.title = Brand.name
        w.isReleasedWhenClosed = false
        w.setContentSize(NSSize(width: 1130, height: 700))
        let restored = w.setFrameUsingName("TaktiDetails")
        // A saved frame on a display that is gone (or mostly off every screen) is not used.
        if !restored || !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(w.frame).width > 200 }) { w.center() }
        if Env.all["TAKTI_SMOKE"] != "1" { w.setFrameAutosaveName("TaktiDetails") }
        note("make: done, saved frame \(restored ? "used" : "none"), frame \(describe(w.frame))")
        return w
    }

    static func describe(_ r: NSRect) -> String {
        "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width)), \(Int(r.height)))"
    }
}
