import AppKit
import SwiftUI
import TaktiCore

/// Opens the Details window (its Settings tab included) and brings it in front. The window is
/// AppKit's own, made here, not a SwiftUI scene: the panel's view lives in an AppKit panel
/// with no scene around it, so SwiftUI's openWindow could do nothing there (seen on a Mac
/// where no window was made at all). The toolbar and title still come from the SwiftUI view.
/// The panel never activates Takti, and since macOS 14 an app that is not active may not
/// take focus on its own, so the window is also ordered to the front directly, then made key.
@MainActor
enum DetailsFront {
    static let id = "details"
    private static var made: NSWindow?

    static func window() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(id) == true && $0.isVisible }
    }

    static func show(model: AppModel, tab: Int = 0) {
        let w = made ?? make(model: model, tab: tab)
        made = w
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

    private static func make(model: AppModel, tab: Int) -> NSWindow {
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
        if !w.setFrameUsingName("TaktiDetails") { w.center() }
        w.setFrameAutosaveName("TaktiDetails")
        return w
    }
}
