import AppKit
import TaktiCore

/// Test aid: with TAKTI_SMOKE=1 and TAKTI_POPLOG=<file>, log the status item's screen frame,
/// then wait for the real menu bar panel to open (a click on the item) and measure it three
/// times: before "Logged cost" expands, after it expands, and after it collapses. Each line
/// gives the panel's class, frame height and its content's fitting height. Nothing here runs
/// in normal use.
@MainActor
enum PopLog {
    static func start(_ path: String) {
        var lines: [String] = []
        func write() { try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8) }
        Task { @MainActor in
            await UICheck.pause(1)
            for b in NSApp.windows.flatMap({ allViews($0.contentView) }).compactMap({ $0 as? NSStatusBarButton }) {
                let f = b.window.map { b.convert(b.bounds, to: nil).offsetBy(dx: $0.frame.minX, dy: $0.frame.minY) } ?? .zero
                let top = NSScreen.screens.first?.frame.maxY ?? 0
                lines.append("status item: screen frame \(f), click at x \(Int(f.midX)) y-from-top \(Int(top - f.midY))")
                if let w = b.window, w.responds(to: NSSelectorFromString("statusItem")),
                   let item = w.value(forKey: "statusItem") as? NSStatusItem {
                    lines.append("status item: autosave \(item.autosaveName), visible \(item.isVisible)")
                }
            }
            for (k, v) in UserDefaults.standard.dictionaryRepresentation() where k.hasPrefix("NSStatusItem") {
                lines.append("default \(k) = \(v)")
            }
            write()
            UserDefaults.standard.set(false, forKey: "loggedCostExpanded")
            var panel: NSWindow?
            for _ in 0..<240 where panel == nil {
                await UICheck.pause(0.25)
                panel = NSApp.windows.first { $0.isVisible && $0.contentView.map { UICheck.findFrame($0, label: "Logged cost, estimated") != nil } == true }
            }
            guard let pw = panel, let pc = pw.contentView else {
                lines.append("panel: never opened"); write(); return
            }
            @MainActor func measure(_ step: String) {
                let fit = pc.fittingSize.height
                lines.append("\(step): \(type(of: pw)) frame height \(Int(pw.frame.height)), top \(Int(pw.frame.maxY)), content fitting height \(Int(fit)), blank below \(Int(pw.frame.height - fit)), minSize \(pw.minSize.height), contentMinSize \(pw.contentMinSize.height)")
                write()
            }
            await UICheck.pause(1)
            measure("before expanding")
            UserDefaults.standard.set(true, forKey: "loggedCostExpanded")
            await UICheck.pause(1.2)
            measure("after expanding")
            UserDefaults.standard.set(false, forKey: "loggedCostExpanded")
            await UICheck.pause(1.2)
            measure("after collapsing")
            UICheck.snap(pc, to: path + ".collapsed.png")
            lines.append("done"); write()
        }
    }
}
