import AppKit
import TaktiCore
import SwiftUI

/// Test aid: with TAKTI_SMOKE=1 and TAKTI_UICHECK=<dir>, host the real popover in a key
/// window, then:
/// 1. write its accessibility tree (role, label, value) to <dir>/ax.txt,
/// 2. move the mouse over bar 5 with real mouse-moved events and render <dir>/hover.png,
/// 3. send Right Arrow key presses to the chart and render <dir>/keys.png,
/// and quit. Fixture data only; nothing here runs in normal use.
@MainActor
enum UICheck {
    final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    static func runIfRequested(_ model: AppModel) -> Bool {
        guard let dir = Env.all["TAKTI_UICHECK"] else { return false }
        Task { @MainActor in
            model.recompute()
            UserDefaults.standard.set(false, forKey: "loggedCostExpanded")
            let hv = NSHostingView(rootView: PopoverView(model: model).fixedSize())
            let size = hv.fittingSize
            let w = KeyWindow(contentRect: CGRect(x: 200, y: 200, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .aqua)
            w.contentView = hv
            w.acceptsMouseMovedEvents = true
            NSApp.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            await pause(0.6)

            var lines: [String] = []
            if let f = DisplayFont.ctFont(size: 28) {
                let v = (CTFontCopyVariation(f) as? [Int: Double]) ?? [:]
                lines.append("display font: \(CTFontCopyFamilyName(f)) wght \(v[0x77676874] ?? -1) opsz \(v[0x6F70737A] ?? -1)")
            } else {
                lines.append("display font: system fallback")
            }
            // The live status item: its title should be plain text (system label color), with
            // the dot as the button image.
            for sw in NSApp.windows where String(describing: type(of: sw)).contains("StatusBar") {
                for b in allViews(sw.contentView).compactMap({ $0 as? NSStatusBarButton }) {
                    let fixed = b.attributedTitle.length > 0
                        && b.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) != nil
                    lines.append("status item: title \"\(b.title)\", image \(b.image.map { "\($0.size), template \($0.isTemplate)" } ?? "none"), title color \(fixed ? String(describing: b.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil)!) : "default")")
                }
            }
            walk(hv, depth: 0, into: &lines)
            try? lines.joined(separator: "\n").write(toFile: "\(dir)/ax.txt", atomically: true, encoding: .utf8)

            // Bar 5 sits in the chart frame: 16 pt inset, chart top at popover y 96 (comp).
            let barW = (308.0 - 2 * 22) / 23
            let x = 16 + 5 * (barW + 2) + barW / 2
            let yFromTop = 96.0 + 40
            let p = NSPoint(x: x, y: size.height - yFromTop)
            for dx in [-30.0, -10, 0] {
                let pt = NSPoint(x: p.x + dx, y: p.y)
                if let e = NSEvent.mouseEvent(with: .mouseMoved, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                    w.sendEvent(e)
                    hv.mouseMoved(with: e)
                }
                await pause(0.05)
            }
            await pause(0.4)
            snap(hv, to: "\(dir)/hover.png")

            // Keyboard: focus the chart with Tab, then Right Arrow twice.
            if let e = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0,
                                          windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                w.sendEvent(e)
            }
            await pause(0.3)
            w.makeFirstResponder(hv)
            var tabs = 0
            for (code, chars) in [(48, "\t"), (124, String(UnicodeScalar(NSRightArrowFunctionKey)!)), (124, String(UnicodeScalar(NSRightArrowFunctionKey)!))] {
                if code == 48 { tabs += 1 }
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: code == 124 ? [.numericPad, .function] : [],
                                                timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: chars,
                                                charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code)) {
                        w.sendEvent(e)
                    }
                }
                await pause(0.3)
            }
            snap(hv, to: "\(dir)/keys.png")

            // 4. Expand and collapse "Logged cost": the window must keep its top edge, match
            // the content's height, and the button must not move.
            var rz: [String] = []
            @MainActor func measure(_ step: String) {
                let fit = hv.fittingSize.height
                let button = findFrame(hv, label: "Logged cost, estimated")
                let offset = button.map { w.frame.maxY - $0.maxY } ?? -1
                rz.append("\(step): window top \(Int(w.frame.maxY)), window height \(Int(w.frame.height)), content height \(Int(fit)), blank below \(Int(w.frame.height - fit)), button top from window top \(Int(offset))")
            }
            measure("collapsed")
            UserDefaults.standard.set(true, forKey: "loggedCostExpanded")
            await pause(0.6)
            measure("expanded")
            snap(hv, to: "\(dir)/expanded.png")
            UserDefaults.standard.set(false, forKey: "loggedCostExpanded")
            await pause(0.6)
            measure("collapsed again")
            // The same in the real menu bar panel: click the status item, then expand and
            // collapse inside the window MenuBarExtra made.
            if let b = NSApp.windows.flatMap({ allViews($0.contentView) }).compactMap({ $0 as? NSStatusBarButton }).first {
                b.performClick(nil)
                await pause(1.0)
                let panel = NSApp.windows.first { $0 !== w && $0.isVisible && $0.contentView.map { findFrame($0, label: "Logged cost, estimated") != nil } == true }
                if let pw = panel, let pc = pw.contentView {
                    rz.append("live panel: \(type(of: pw))")
                    @MainActor func live(_ step: String) {
                        let fit = pc.fittingSize.height
                        let button = findFrame(pc, label: "Logged cost, estimated")
                        let offset = button.map { pw.frame.maxY - $0.maxY } ?? -1
                        rz.append("live \(step): window top \(Int(pw.frame.maxY)), window height \(Int(pw.frame.height)), content height \(Int(fit)), blank below \(Int(pw.frame.height - fit)), button top from window top \(Int(offset))")
                    }
                    live("collapsed")
                    UserDefaults.standard.set(true, forKey: "loggedCostExpanded")
                    await pause(0.8)
                    live("expanded")
                    snap(pc, to: "\(dir)/live-expanded.png")
                    UserDefaults.standard.set(false, forKey: "loggedCostExpanded")
                    await pause(0.8)
                    live("collapsed again")
                    snap(pc, to: "\(dir)/live-collapsed.png")
                } else {
                    rz.append("live panel: not found; windows: " + NSApp.windows.map { "\(type(of: $0)) visible \($0.isVisible) h \(Int($0.frame.height))" }.joined(separator: ", "))
                }
            } else {
                rz.append("live panel: no status item button")
            }
            try? rz.joined(separator: "\n").write(toFile: "\(dir)/resize.txt", atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
        return true
    }

    /// The screen frame of the first accessibility element with this label.
    static func findFrame(_ el: Any, label: String, depth: Int = 0) -> NSRect? {
        guard depth < 40, let o = el as? NSObject else { return nil }
        let ls = NSSelectorFromString("accessibilityLabel")
        if o.responds(to: ls), let v = o.perform(ls)?.takeUnretainedValue() as? String, v == label {
            let fs = NSSelectorFromString("accessibilityFrame")
            if o.responds(to: fs), let f = o.value(forKey: "accessibilityFrame") as? NSRect { return f }
        }
        let cs = NSSelectorFromString("accessibilityChildren")
        if o.responds(to: cs), let kids = o.perform(cs)?.takeUnretainedValue() as? [Any] {
            for c in kids { if let f = findFrame(c, label: label, depth: depth + 1) { return f } }
        }
        return nil
    }

    /// The accessibility element with this label (the same search as findFrame).
    static func findElement(_ el: Any, label: String, depth: Int = 0) -> Any? {
        guard depth < 40, let o = el as? NSObject else { return nil }
        let ls = NSSelectorFromString("accessibilityLabel")
        if o.responds(to: ls), let v = o.perform(ls)?.takeUnretainedValue() as? String, v == label { return o }
        let cs = NSSelectorFromString("accessibilityChildren")
        if o.responds(to: cs), let kids = o.perform(cs)?.takeUnretainedValue() as? [Any] {
            for c in kids { if let f = findElement(c, label: label, depth: depth + 1) { return f } }
        }
        return nil
    }

    static func pause(_ s: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
    }

    static func snap(_ hv: NSView, to path: String) {
        guard let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) else { return }
        hv.cacheDisplay(in: hv.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func walk(_ el: Any, depth: Int, into lines: inout [String]) {
        guard depth < 40, let o = el as? NSObject else { return }
        func str(_ sel: String) -> String {
            let s = NSSelectorFromString(sel)
            guard o.responds(to: s), let v = o.perform(s)?.takeUnretainedValue() else { return "" }
            if let t = v as? String { return t }
            if let t = v as? NSAttributedString { return t.string }
            if let r = v as? NSAccessibility.Role { return r.rawValue }
            return "\(v)"
        }
        let role = str("accessibilityRole")
        let label = str("accessibilityLabel")
        let value = str("accessibilityValue")
        let title = str("accessibilityTitle")
        if !(label.isEmpty && value.isEmpty && title.isEmpty) || role == "AXButton" {
            lines.append(String(repeating: "  ", count: depth) + "\(role) | \(label) | \(title) | \(value)")
        }
        let cs = NSSelectorFromString("accessibilityChildren")
        if o.responds(to: cs), let kids = o.perform(cs)?.takeUnretainedValue() as? [Any] {
            for c in kids { walk(c, depth: depth + 1, into: &lines) }
        } else if depth == 0 {
            lines.append("(no children: \(type(of: o)))")
        }
    }
}

func allViews(_ v: NSView?) -> [NSView] {
    guard let v else { return [] }
    return [v] + v.subviews.flatMap { allViews($0) }
}
