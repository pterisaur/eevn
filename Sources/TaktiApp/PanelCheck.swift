import AppKit
import SwiftUI
import TaktiCore

/// Self-check of the menu bar panel. With TAKTI_SMOKE=1 and TAKTI_PANELCHECK=<dir>, Eevn opens
/// its panel and checks it: placement on the status item's screen, the look (12 pt corners,
/// no border, its own shadow), the top edge kept while Logged cost expands and collapses,
/// closing on Escape, the icon, another menu, another app and Eevn's Details window, and the
/// VoiceOver tree. It writes <dir>/panel.txt (one "ok" or "FAIL" line per check, then
/// "result: pass" or "result: fail (n)") and renders the panel with its shadow in light and
/// dark (panel-light.png, panel-dark.png), then quits. Nothing here runs in normal use.
@MainActor
enum PanelCheck {
    static func runIfRequested(_ d: AppDelegate) {
        guard Env.all["TAKTI_SMOKE"] == "1", let dir = Env.all["TAKTI_PANELCHECK"], let pc = d.panel else { return }
        Task { @MainActor in
            var lines: [String] = []
            var failures = 0
            func write() { try? lines.joined(separator: "\n").write(toFile: "\(dir)/panel.txt", atomically: true, encoding: .utf8) }
            func check(_ ok: Bool, _ what: String) {
                if !ok { failures += 1 }
                lines.append("\(ok ? "ok  " : "FAIL") \(what)")
                write()
            }
            func note(_ s: String) { lines.append("     \(s)"); write() }
            // A check that needs Eevn in front (the keyboard, or SwiftUI's accessibility tree,
            // which it builds only for an active app) is skipped, not failed, when Eevn could
            // not come to the front, as when started over ssh outside the logged-in session.
            var front = true
            let noFront = "skipped: Eevn could not come to the front (started outside the logged-in session, for example over ssh), so the keyboard and VoiceOver can't be checked"
            func frontCheck(_ ok: Bool, _ what: String) {
                if ok || front { check(ok, what) } else { lines.append("skip \(what): \(noFront)"); write() }
            }
            let details: () -> Bool = { DetailsFront.window() != nil }
            // Fixtures only: never the real data folder.
            guard let home = Env.all["TAKTI_HOME"], !home.isEmpty else {
                lines.append("refused: set TAKTI_HOME to a test folder (for example TAKTI_HOME=$(mktemp -d)); the self-check never runs on the real data folder")
                lines.append("result: fail (not run)")
                write()
                NSApp.terminate(nil)
                return
            }

            // Another Eevn may be running (the installed one): the check still runs, in this
            // process only. It shares settings with it, so the one setting the check changes
            // (Logged cost expanded) is put back at the end.
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: Brand.bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty { note("another \(Brand.name) is running (pid \(others.map { String($0.processIdentifier) }.joined(separator: ", "))); checking this copy only") }
            let expandedBefore = Prefs.defaults.object(forKey: "loggedCostExpanded")
            func restore() {
                if let v = expandedBefore { Prefs.defaults.set(v, forKey: "loggedCostExpanded") }
                else { Prefs.defaults.removeObject(forKey: "loggedCostExpanded") }
            }

            await UICheck.pause(1.5)
            check(!NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }, "no window opens at launch")
            // An empty test home gets a fixture reading, so the full panel shows (not the
            // first-run text). It is written only inside TAKTI_HOME.
            if d.model.engine.readingFile().reading == nil {
                let now = Clock.now()
                let next = Calendar.current.date(byAdding: .month, value: 1, to: Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: now)) ?? now)
                d.model.engine.record(.success(Reading(takenAt: now, usedDollars: 480, limitDollars: 1000, source: "oauth", resetsAt: next)),
                                      diagnostics: "self-check fixture reading")
                note("empty test home: wrote a fixture reading ($480 of $1,000)")
            }
            d.model.recompute()
            Prefs.defaults.set(false, forKey: "loggedCostExpanded")
            // SwiftUI builds its accessibility tree for an active app (or for VoiceOver).
            NSApp.activate(ignoringOtherApps: true)
            await UICheck.pause(0.5)
            front = NSApp.isActive
            if !front { note("Eevn is not the active app after asking to activate; checks that need it are skipped") }

            // The status item.
            let b = pc.item.button
            check(b?.image != nil && b?.title.isEmpty == false, "status item: mark and amount (\"\(b?.title ?? "")\")")
            check(b?.accessibilityLabel()?.hasPrefix("Claude budget") == true, "status item: VoiceOver label (\(b?.accessibilityLabel() ?? "none"))")
            let items = NSApp.windows.filter { String(describing: type(of: $0)).contains("StatusBar") }
                .compactMap { $0.value(forKey: "statusItem") as? NSStatusItem }
            let extra = items.filter { $0 !== pc.item && $0.isVisible }
            check(extra.isEmpty && pc.item.isVisible,
                  "status item: this copy shows one item in the menu bar (\(items.count) made, \(extra.count) extra visible)")
            guard let (r, vis) = pc.anchor() else { check(false, "status item: has a screen frame"); write(); NSApp.terminate(nil); return }
            note("status item \(r), its screen's visible frame \(vis)")

            // Open.
            pc.handle(.iconClick)
            await UICheck.pause(0.8)
            let p = pc.panel
            check(pc.state == .open && p.isVisible, "open: icon opens the panel")
            frontCheck(p.isKeyWindow, "open: the panel takes the keyboard")
            let content = p.convertToScreen(p.clip.frame)
            let want = PanelGeometry.contentFrame(anchor: r, size: content.size, visible: vis)
            // Window frames land on whole points, so up to 1 pt off the exact math.
            check(abs(content.minX - want.minX) <= 1 && abs(content.maxY - want.maxY) <= 1,
                  "open: placed under the item on its screen (content \(content), expected \(want))")
            check(vis.insetBy(dx: -0.5, dy: -0.5).contains(content), "open: inside the screen's visible frame")
            check(content.width == PanelChrome.width, "open: 340 pt wide")
            check(p.level == .popUpMenu && p.collectionBehavior.contains(.canJoinAllSpaces) && p.collectionBehavior.contains(.fullScreenAuxiliary),
                  "open: menu level, every Space, over full-screen apps")
            check(p.styleMask.contains(.nonactivatingPanel) && !p.styleMask.contains(.titled) && !p.hasShadow, "look: borderless, non-activating, no system shadow")
            check(p.clip.layer?.cornerRadius == 12 && p.clip.layer?.borderWidth == 0, "look: 12 pt corners, no border")
            let sl = p.shadowView.layer
            let alpha = shadowAlpha(p)
            check(abs(alpha - CGFloat(PanelChrome.shadowOpacity)) < 0.01 && sl?.shadowPath != nil && (sl?.shadowRadius ?? 0) > 4,
                  "look: its own soft shadow (alpha \(alpha), layer radius \(sl?.shadowRadius ?? -1), offset \(sl?.shadowOffset ?? .zero))")
            check(p.contentView?.accessibilityRole() == .popover, "VoiceOver: the panel is a popover")
            for _ in 0..<10 where UICheck.findFrame(p, label: "Details\u{2026}") == nil { await UICheck.pause(0.3) }
            var ax: [String] = []
            UICheck.walk(p, depth: 0, into: &ax)
            frontCheck(UICheck.findFrame(p, label: "Details\u{2026}") != nil, "VoiceOver: panel content reachable (\(ax.count) elements)")
            check((pc.accessibilityTarget as AnyObject?) === p.host, "VoiceOver: focus sent into the panel")

            // Resize in place.
            let top = p.frame.maxY, h0 = p.clip.frame.height
            Prefs.defaults.set(true, forKey: "loggedCostExpanded")
            await UICheck.pause(1)
            let h1 = p.clip.frame.height
            check(h1 > h0 + 20 && abs(p.frame.maxY - top) < 0.5, "resize: Logged cost expands \(Int(h0)) to \(Int(h1)) pt, top edge kept")
            Prefs.defaults.set(false, forKey: "loggedCostExpanded")
            await UICheck.pause(1)
            check(abs(p.clip.frame.height - h0) < 0.5 && abs(p.frame.maxY - top) < 0.5, "resize: collapses back to \(Int(p.clip.frame.height)) pt, top edge kept")

            for dark in [false, true] {
                p.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                await UICheck.pause(0.5)
                render(p, to: "\(dir)/panel-\(dark ? "dark" : "light").png")
            }
            p.appearance = nil

            // Closing.
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: p.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                        isARepeat: false, keyCode: 53) {
                NSApp.postEvent(e, atStart: false)
            }
            await UICheck.pause(0.4)
            check(pc.state == .closed && !p.isVisible, "close: Escape")
            check((pc.accessibilityTarget as AnyObject?) === b, "VoiceOver: focus sent back to the status item")
            pc.handle(.iconClick); await UICheck.pause(0.3)
            pc.handle(.iconClick); await UICheck.pause(0.3)
            check(pc.state == .closed && !p.isVisible, "close: the icon again")
            pc.handle(.iconClick); await UICheck.pause(0.3)
            DistributedNotificationCenter.default().postNotificationName(PanelController.menuTracking, object: nil, userInfo: nil, deliverImmediately: true)
            await UICheck.pause(0.6)
            check(pc.state == .closed && !p.isVisible, "close: another menu (or menu bar item) opens")
            pc.handle(.iconClick); await UICheck.pause(0.3)
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared)
            await UICheck.pause(0.8)
            check(pc.state == .closed && !p.isVisible, "close: another app activates")
            pc.handle(.iconClick); await UICheck.pause(0.8)
            check(pc.state == .open && p.clip.frame.height > 100,
                  "open again: full height (\(Int(p.clip.frame.height)) pt, state \(pc.state), visible \(p.isVisible), last change \(pc.lastChange.map { "\($0)" } ?? "none"))")

            // A click in the transparent margin (the shadow's room) counts as outside.
            if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 4, y: 4), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                NSApp.postEvent(e, atStart: false)
            }
            await UICheck.pause(0.5)
            check(pc.state == .closed && !p.isVisible, "close: click in the shadow margin")
            let m = PanelGeometry.contentInWindow(windowSize: p.frame.size)
            let reach = (p.shadowView.layer?.shadowRadius ?? 0) * 3, dy = -(p.shadowView.layer?.shadowOffset.height ?? 0)
            check(reach > 0 && m.minX >= reach && p.frame.height - m.maxY >= reach - dy && m.minY >= reach + dy,
                  "look: margin holds the whole shadow (sides \(m.minX), top \(p.frame.height - m.maxY), bottom \(m.minY))")
            // Details, asked for directly: separates "the window can't be made or shown" from
            // "the click never reached the button".
            DetailsFront.show(model: d.model)
            for _ in 0..<10 where DetailsFront.window()?.isKeyWindow != true { await UICheck.pause(0.3) }
            let direct = DetailsFront.window()
            check(direct != nil, "Details opens when asked directly")
            check(direct?.toolbar == nil && direct?.titlebarAppearsTransparent == true && direct?.title == "This month",
                  "This month: titled, transparent title bar, no toolbar band")
            direct?.close(); await UICheck.pause(0.5)
            check(DetailsFront.window() == nil, "Details closes")
            // Settings, asked for directly: its own window, the sidebar under a transparent title bar.
            SettingsFront.show(model: d.model)
            for _ in 0..<10 where SettingsFront.window()?.isKeyWindow != true { await UICheck.pause(0.3) }
            let sw = SettingsFront.window()
            check(sw != nil && sw?.toolbar == nil && sw?.titlebarAppearsTransparent == true
                  && sw?.styleMask.contains(.fullSizeContentView) == true,
                  "Settings opens in its own window: full-size content, transparent title bar, no toolbar")
            check(sw.map { abs($0.contentLayoutRect.width - 980) < 1 } ?? false, "Settings: 980 pt wide (\(Int(sw?.contentLayoutRect.width ?? 0)))")
            sw?.close(); await UICheck.pause(0.5)
            check(SettingsFront.window() == nil, "Settings closes")

            pc.handle(.iconClick); await UICheck.pause(0.5)
            // Details, clicked in the panel.
            if let f = UICheck.findFrame(p.host, label: "Details\u{2026}") {
                let presses = DetailsFront.buttonPresses
                // An in-process accessibility frame is in screen coordinates, bottom-left origin,
                // like a window frame (not flipped like the cross-process AX API).
                let screenPt = NSPoint(x: f.midX, y: f.midY)
                let pt = p.convertPoint(fromScreen: screenPt)
                let hit = p.contentView?.hitTest(p.contentView?.superview?.convert(pt, from: nil) ?? pt)
                note("click: button frame \(DetailsFront.describe(f)), click at \(DetailsFront.describe(NSRect(origin: screenPt, size: .zero))) on screen, \(DetailsFront.describe(NSRect(origin: pt, size: .zero))) in the panel (panel \(DetailsFront.describe(p.frame))), hits \(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        p.sendEvent(e)
                    }
                    await UICheck.pause(0.1)
                }
                for _ in 0..<10 where !(details() && DetailsFront.window()?.isKeyWindow == true) { await UICheck.pause(0.3) }
                check(DetailsFront.buttonPresses > presses, "click: reaches the Details button")
                if DetailsFront.buttonPresses == presses, let el = UICheck.findElement(p.host, label: "Details\u{2026}") as? NSObject,
                   el.responds(to: NSSelectorFromString("accessibilityPerformPress")) {
                    // The synthetic click missed; press the button the way VoiceOver does.
                    _ = el.perform(NSSelectorFromString("accessibilityPerformPress"))
                    for _ in 0..<10 where !(details() && DetailsFront.window()?.isKeyWindow == true) { await UICheck.pause(0.3) }
                    note("click missed; pressed through accessibility instead: button ran \(DetailsFront.buttonPresses > presses)")
                }
                let w = DetailsFront.window()
                note("windows: " + NSApp.windows.filter(\.isVisible).map { "\($0.identifier?.rawValue ?? String(describing: type(of: $0)))\($0.isKeyWindow ? " (key)" : "")" }.joined(separator: ", "))
                check(details(), "Details button opens the Details window")
                check(w?.isKeyWindow == true && (w?.occlusionState.contains(.visible) ?? false || NSApp.isActive),
                      "Details window is in front and takes the keyboard (app active \(NSApp.isActive))")
                check(pc.state == .closed && !p.isVisible, "close: Details window comes forward")
                check(w != nil && w === direct, "Details reuses its one window")
                w?.close()
            } else {
                frontCheck(false, "Details button found (clicked through its accessibility frame)")
            }
            for t in DetailsFront.trace { note("trace: \(t)") }
            check(NSApp.isRunning, "app keeps running with the panel closed")
            restore()
            let skips = lines.filter { $0.hasPrefix("skip") }.count
            lines.append(failures == 0 ? "result: pass\(skips > 0 ? " (\(skips) skipped)" : "")" : "result: fail (\(failures))")
            write()
            NSApp.terminate(nil)
        }
    }

    /// The shadow's effective opacity: the layer's opacity times its color's alpha.
    static func shadowAlpha(_ p: TaktiPanel) -> CGFloat {
        guard let l = p.shadowView.layer, let c = l.shadowColor else { return 0 }
        return CGFloat(l.shadowOpacity) * c.alpha
    }

    /// The whole panel window, shadow included, at 2x, on a white canvas like the comp's.
    static func render(_ p: TaktiPanel, to path: String) {
        guard let root = p.contentView else { return }
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        let s = root.bounds.size, scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(s.width * scale), height: Int(s.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: s.width * scale, height: s.height * scale))
        ctx.scaleBy(x: scale, y: scale)
        // The shadow, drawn with the shadow layer's own values (a layer snapshot leaves layer
        // shadows out). Shadow offset and blur are in device pixels, so they take the scale.
        if let sl = p.shadowView.layer {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: sl.shadowOffset.height * scale), blur: sl.shadowRadius * 2 * scale,
                          color: CGColor(gray: 0, alpha: shadowAlpha(p)))
            ctx.addPath(CGPath(roundedRect: p.shadowView.frame, cornerWidth: PanelChrome.cornerRadius,
                               cornerHeight: PanelChrome.cornerRadius, transform: nil))
            let dark = p.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ctx.setFillColor(CGColor(gray: dark ? 0.12 : 0.98, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
        }
        // The content, clipped to the panel's corners.
        if let rep = p.host.bitmapImageRepForCachingDisplay(in: p.host.bounds), let clipLayer = p.clip.layer {
            p.host.cacheDisplay(in: p.host.bounds, to: rep)
            if let img = rep.cgImage {
                ctx.saveGState()
                let f = p.clip.frame
                ctx.addPath(CGPath(roundedRect: f, cornerWidth: clipLayer.cornerRadius, cornerHeight: clipLayer.cornerRadius, transform: nil))
                ctx.clip()
                ctx.draw(img, in: f)
                ctx.restoreGState()
            }
        }
        guard let img = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
