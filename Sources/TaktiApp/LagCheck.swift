import AppKit
import TaktiCore
import SwiftUI

/// Test aid: with TAKTI_LAGCHECK=<file> (and TAKTI_SMOKE=1), keep the popover up in an offscreen
/// window as if open, switch the palette through the same path as the Appearance pane, and time
/// how long until the live popover draws exactly what a freshly opened one draws with the new
/// palette (chart, legend and pace colors). Gives up after 10 s. Then the same for the menu bar
/// mark (its image must change). Writes one line per measurement, then quits.
@MainActor
enum LagCheck {
    static func runIfRequested(_ model: AppModel) -> Bool {
        guard let path = Env.all["TAKTI_LAGCHECK"] else { return false }
        Task { @MainActor in
            model.recompute()
            Prefs.defaults.set(false, forKey: "loggedCostExpanded")
            let saved = model.settings
            var lines: [String] = []
            for dark in [false, true] {
                model.change("lag check: start") { $0.palette = nil }
                lines.append(measure(model, dark: dark, to: "green-sand-red"))
            }
            let before = MenuBarImage.render(model.status, settings: model.settings, dark: false).tiffRepresentation
            let t0 = DispatchTime.now()
            model.change("lag check: menu bar shape") { $0.menuBarMark = "gauge"; $0.menuBarColor = "palette" }
            let after = MenuBarImage.render(model.status, settings: model.settings, dark: false).tiffRepresentation
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
            lines.append("menu bar mark: \(before != after ? "changed" : "UNCHANGED") \(String(format: "%.0f", ms)) ms after the change")
            model.change("lag check: restore") { $0.palette = saved.palette; $0.menuBarMark = saved.menuBarMark; $0.menuBarColor = saved.menuBarColor }
            try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
        return true
    }

    static func window(_ view: some View, dark: Bool) -> (NSWindow, NSHostingView<AnyView>) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let hv = NSHostingView(rootView: AnyView(view.environment(\.colorScheme, dark ? .dark : .light)))
        hv.appearance = appearance
        let size = CGSize(width: 340, height: max(40, hv.fittingSize.height))
        let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -7000, y: -7000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = appearance
        hv.frame = CGRect(origin: .zero, size: size)
        w.contentView = hv
        w.orderFrontRegardless()
        hv.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        return (w, hv)
    }

    static func pixels(_ hv: NSView) -> Data? {
        guard let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) else { return nil }
        hv.cacheDisplay(in: hv.bounds, to: rep)
        return rep.bitmapData.map { Data(bytes: $0, count: rep.bytesPerRow * rep.pixelsHigh) }
    }

    static func measure(_ model: AppModel, dark: Bool, to id: String) -> String {
        // The target first: what a popover opened with the new palette draws.
        let old = model.settings.palette
        model.change("lag check: palette (target)") { $0.palette = id }
        let (fresh, fv) = window(PopoverView(model: model).fixedSize(), dark: dark)
        let target = pixels(fv)
        fresh.orderOut(nil)
        model.change("lag check: palette back") { $0.palette = old }
        // Then a popover left open on the old palette, and the switch, timed.
        let (live, lv) = window(PopoverView(model: model).fixedSize(), dark: dark)
        let start = pixels(lv)
        let t0 = DispatchTime.now()
        model.change("lag check: palette") { $0.palette = id }
        var result = "never within 10 s"
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if let p = pixels(lv), p == target {
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
                result = String(format: "%.0f ms", ms)
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        live.orderOut(nil)
        let differs = start != target ? "" : " (WARNING: target equals start)"
        return "popover \(dark ? "dark" : "light") palette -> \(id): matches a fresh popover after \(result)\(differs)"
    }
}
