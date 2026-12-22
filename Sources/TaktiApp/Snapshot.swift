import AppKit
import TaktiCore
import SwiftUI

/// Test aid: with TAKTI_SNAPSHOT=<dir> (and TAKTI_SMOKE=1), render the popover and the
/// details tabs in light and dark to PNGs, then quit. TAKTI_SNAPSHOT_TAG prefixes the file
/// names. These are harness renders of the SwiftUI views, not screen captures of the menu bar.
@MainActor
enum Snapshot {
    static func runIfRequested(_ model: AppModel) {
        guard let dir = Env.all["TAKTI_SNAPSHOT"] else { return }
        let tag = Env.all["TAKTI_SNAPSHOT_TAG"].map { "\($0)-" } ?? ""
        Task { @MainActor in
            model.recompute()
            Prefs.defaults.set(false, forKey: "loggedCostExpanded")
            if let c = model.chart {
                let w = NSHostingView(rootView: ChartLegend(model: c).content.fixedSize()).fittingSize.width
                let note = "legend natural width \(Int(w.rounded())) of \(Int(DaysChart.width)) pt: \(w <= DaysChart.width ? "fits" : "TRUNCATES")\n"
                try? note.write(toFile: "\(dir)/\(tag)legend.txt", atomically: true, encoding: .utf8)
            }
            for dark in [false, true] {
                let mode = dark ? "dark" : "light"
                host(PopoverView(model: model).fixedSize(), width: 340, dark: dark, to: "\(dir)/\(tag)popover-\(mode).png")
                host(MenuBarPreview(model: model), width: 200, dark: dark, to: "\(dir)/\(tag)menubar-\(mode).png")
            }
            // The widgets, side by side as on the Figma Widgets page (2x, transparent around them).
            WidgetSnapshot.write(model, to: "\(dir)/\(tag)widgets.png")
            host(PopoverView(model: model, tipAt: 5).fixedSize(), width: 340, dark: false, to: "\(dir)/\(tag)popover-tooltip-light.png")
            Prefs.defaults.set(true, forKey: "loggedCostExpanded")
            host(PopoverView(model: model).fixedSize(), width: 340, dark: false, to: "\(dir)/\(tag)popover-logged-light.png")
            Prefs.defaults.set(false, forKey: "loggedCostExpanded")
            if Env.all["TAKTI_SNAPSHOT_TIPS"] == "1" {
                // Hovered bars: first and last day, the tallest day, a day off, today.
                let pts = model.series
                var picks: [(String, String)] = []
                if let f = pts.first { picks.append(("first", f.date)) }
                if let l = pts.last { picks.append(("last", l.date)) }
                if let t = pts.max(by: { $0.dollars < $1.dollars }) { picks.append(("tallest", t.date)) }
                if let o = pts.first(where: { !$0.isWorkday && $0.dollars > 0 }) ?? pts.first(where: { !$0.isWorkday }) { picks.append(("dayoff", o.date)) }
                let days = model.chart?.days ?? []
                var tips: [(String, Int)] = [("first", 0), ("last", max(0, days.count - 1))]
                if let t = days.indices.max(by: { days[$0].height < days[$1].height }) { tips.append(("tallest", t)) }
                if let t = days.firstIndex(where: { $0.kind == .today }) { tips.append(("today", t)) }
                if let t = pts.first(where: \.isToday) { picks.append(("today", t.date)) }
                for dark in [false, true] {
                    let mode = dark ? "dark" : "light"
                    for (name, date) in picks {
                        host(MonthView(model: model, selectedAt: date).content.padding(16), width: 820, height: 720, dark: dark,
                             to: "\(dir)/\(tag)month-tip-\(name)-\(mode).png")
                    }
                    for (name, i) in tips {
                        host(PopoverView(model: model, tipAt: i).fixedSize(), width: 340, dark: dark, to: "\(dir)/\(tag)popover-tip-\(name)-\(mode).png")
                    }
                }
            }
            if Env.all["TAKTI_SNAPSHOT_HOVER_ID"] != nil {
                // One hovered day cell beside its resting neighbors, and a hovered switch
                // beside a resting one (the switch pair is drawn with the same modifier).
                DaysOffFixture.write(model)
                model.loadFixtureCalendars("1")
                for dark in [false, true] {
                    let mode = dark ? "dark" : "light"
                    host(DaysOffView(model: model, selected: nil, rangeFrom: nil, rangeTo: nil, rangeHalf: false),
                         width: 1130, height: 600, dark: dark, to: "\(dir)/\(tag)hover-cell-\(mode).png")
                    host(SwitchPair(), width: 160, height: 60, dark: dark, to: "\(dir)/\(tag)hover-switch-\(mode).png")
                }
                NSApp.terminate(nil)
                return
            }
            if Hover.forced {
                // Every hover state drawn at once: popover, Days off and Settings, light and dark.
                DaysOffFixture.write(model)
                model.loadFixtureCalendars("1")
                for dark in [false, true] {
                    let mode = dark ? "dark" : "light"
                    host(PopoverView(model: model).fixedSize(), width: 340, dark: dark, to: "\(dir)/\(tag)hover-popover-\(mode).png")
                    host(DaysOffView(model: model, selected: "2026-12-25", rangeFrom: nil, rangeTo: nil, rangeHalf: false),
                         width: 1130, height: 600, dark: dark, to: "\(dir)/\(tag)hover-daysoff-\(mode).png")
                    host(SettingsView(model: model), width: 900, height: 500, dark: dark, to: "\(dir)/\(tag)hover-settings-\(mode).png")
                }
                NSApp.terminate(nil)
                return
            }
            if Env.all["TAKTI_SNAPSHOT_DETAILS"] == "1" {
                for dark in [false, true] {
                    let mode = dark ? "dark" : "light"
                    host(MonthView(model: model).content.padding(16), width: 820, height: 720, dark: dark, to: "\(dir)/\(tag)month-\(mode).png")
                    for sec in SettingsSection.allCases {
                        host(SettingsView(model: model, section: sec), width: 880, height: 566, dark: dark,
                             to: "\(dir)/\(tag)settings-\(sec.rawValue)-\(mode).png")
                    }
                }
                // The This month window at its minimum width and a wide one (x-axis labels).
                for (name, w) in [("min", 900.0), ("wide", 1600.0)] {
                    hostWindow(model, settings: nil, width: w, height: 746, dark: false, to: "\(dir)/\(tag)details-\(name)-light.png")
                }
                // Each window as the app makes it, title bar included, light and dark: This
                // month, then Settings at each pane, and the Changelog sheet's content.
                for dark in [false, true] {
                    let mode = dark ? "dark" : "light"
                    hostWindow(model, settings: nil, width: 1130, height: 837, dark: dark, to: "\(dir)/\(tag)window-month-\(mode).png")
                    for sec in SettingsSection.allCases where sec != .daysOff {
                        hostWindow(model, settings: sec, width: 980, height: 610, dark: dark, to: "\(dir)/\(tag)window-settings-\(sec.rawValue)-\(mode).png")
                    }
                    host(ChangelogSheet(model: model) {}, width: 760, dark: dark, to: "\(dir)/\(tag)window-changelog-\(mode).png")
                }
                DaysOffFixture.write(model)
                let states: [(String, String, String?, String?, String?)] = [
                    ("normal", "1", "2026-12-25", nil, nil), ("range", "1", nil, "2026-12-21", "2026-12-23"),
                    ("error", "denied", "2026-12-25", nil, nil), ("first", "none", nil, nil, nil),
                ]
                for (name, cals, sel, a, b) in states {
                    DaysOffFixture.feedFailed(model, name == "error")
                    model.loadFixtureCalendars(cals)
                    if name == "first" { DaysOffFixture.hideFeeds(model) }
                    for dark in [false, true] {
                        let mode = dark ? "dark" : "light"
                        host(DaysOffView(model: model, selected: sel, rangeFrom: a, rangeTo: b, rangeHalf: name == "range"), width: 1130, height: name == "error" ? 660 : 600,
                             dark: dark, to: "\(dir)/\(tag)daysoff-\(name)-\(mode).png")
                    }
                }
                // The real window's Days off tab with the normal fixture calendars.
                DaysOffFixture.feedFailed(model, false)
                model.loadFixtureCalendars("1")
                for dark in [false, true] {
                    hostWindow(model, settings: .daysOff, width: 980, height: 610, dark: dark, to: "\(dir)/\(tag)window-settings-daysOff-\(dark ? "dark" : "light").png")
                }
                tileCheck(model, to: "\(dir)/\(tag)tiles.txt")
                let add = AddFeedForm(model: model, role: .holidays) {}.frame(width: 340)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.background).shadow(radius: 8, y: 2)).padding(20)
                host(add, width: 391, dark: false, to: "\(dir)/\(tag)daysoff-addfeed-light.png")
                host(add, width: 391, dark: true, to: "\(dir)/\(tag)daysoff-addfeed-dark.png")
            }
            NSApp.terminate(nil)
        }
    }

    /// Selects each palette and menu bar shape in turn and checks that no tile in the
    /// Appearance pane changes its frame, and that the tiles of each grid share one height.
    /// Writes one ok or FAIL line per check, then "result: pass" or "result: fail". Puts the
    /// two settings back afterward (the fixture's settings.json only).
    static func tileCheck(_ model: AppModel, to path: String) {
        let saved = model.settings
        func layout() -> [String: CGRect] {
            TileFrames.frames = [:]
            let hv = NSHostingView(rootView: AppearancePane(model: model).frame(width: 680).fixedSize(horizontal: false, vertical: true))
            hv.frame = CGRect(x: 0, y: 0, width: 680, height: 1000)
            hv.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            return TileFrames.frames
        }
        var lines: [String] = []
        var failed = false
        func check(_ ok: Bool, _ text: String) {
            lines.append("\(ok ? "ok" : "FAIL") \(text)")
            if !ok { failed = true }
        }
        var states: [(String, (inout TaktiCore.Settings) -> Void)] = []
        for p in Palette.schemes { states.append(("palette \(p.id)", { $0.palette = p.id == Palette.schemes[0].id ? nil : p.id })) }
        for g in MenuBarImage.Glyph.allCases { states.append(("shape \(g.rawValue)", { $0.menuBarMark = g.rawValue })) }
        let base = layout()
        check(!base.isEmpty, "tiles recorded: \(base.count)")
        for prefix in ["palette:", "shape:"] {
            let hs = Set(base.filter { $0.key.hasPrefix(prefix) }.map { Int(($0.value.height * 2).rounded()) })
            check(hs.count == 1, "\(prefix) one tile height (\(hs.sorted().map { Double($0) / 2 }))")
        }
        for (name, set) in states {
            model.change("tile check: \(name)", set)
            let f = layout()
            let moved = base.keys.filter { k in
                guard let a = base[k], let b = f[k] else { return true }
                return abs(a.minX - b.minX) > 0.5 || abs(a.minY - b.minY) > 0.5 || abs(a.width - b.width) > 0.5 || abs(a.height - b.height) > 0.5
            }
            check(moved.isEmpty, "\(name) selected: every tile frame unchanged\(moved.isEmpty ? "" : " (changed: \(moved.sorted().joined(separator: ", ")))")")
        }
        model.change("tile check: restore") { $0.palette = saved.palette; $0.menuBarMark = saved.menuBarMark }
        lines.append("result: \(failed ? "fail" : "pass")")
        try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// A window as the app shows it (WindowChrome, the same as DetailsFront and SettingsFront),
    /// drawn with its title bar: This month when `settings` is nil, else Settings at that pane.
    static func hostWindow(_ model: AppModel, settings: SettingsSection?, width: CGFloat, height: CGFloat, dark: Bool, to path: String) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let w: NSWindow
        if let sec = settings {
            w = NSWindow(contentViewController: WindowChrome.host(SettingsView(model: model, section: sec)))
            WindowChrome.configure(w, title: sec.title)
        } else {
            w = NSWindow(contentViewController: WindowChrome.host(DetailsWindow(model: model)))
            WindowChrome.configure(w, title: DetailsWindow.title(model))
        }
        w.appearance = appearance
        w.setContentSize(NSSize(width: width, height: height))
        w.setFrameOrigin(NSPoint(x: -8000, y: -8000))
        w.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        guard let frame = w.contentView?.superview else { return }
        frame.layoutSubtreeIfNeeded()
        guard let rep = scaledRep(frame) else { return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        w.orderOut(nil)
    }

    /// Test aid: TAKTI_SNAPSHOT_SCALE=2 renders at 2x (for README images) even on a 1x display.
    static func scaledRep(_ v: NSView) -> NSBitmapImageRep? {
        let k = CGFloat(Double(Env.all["TAKTI_SNAPSHOT_SCALE"] ?? "") ?? 1)
        guard k > 1 else { return v.bitmapImageRepForCachingDisplay(in: v.bounds) }
        let b = v.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * k), pixelsHigh: Int(b.height * k),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = b.size
        return rep
    }

    /// Renders inside a real offscreen window with the chosen appearance, so AppKit-backed
    /// controls draw too.
    static func host(_ view: some View, width: CGFloat, height: CGFloat? = nil, dark: Bool, to path: String) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = view.background(dark ? Color(white: 0.15) : Color(white: 0.97)).environment(\.colorScheme, dark ? .dark : .light)
        let hv = NSHostingView(rootView: AnyView(height.map { AnyView(root.frame(width: width, height: $0, alignment: .top)) } ?? AnyView(root.frame(width: width))))
        hv.appearance = appearance
        let fit = hv.fittingSize
        let size = CGSize(width: width, height: height ?? max(40, fit.height))
        let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = appearance
        w.backgroundColor = dark ? NSColor(white: 0.15, alpha: 1) : .windowBackgroundColor
        hv.frame = CGRect(origin: .zero, size: size)
        w.contentView = hv
        w.orderFrontRegardless()
        hv.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let rep = scaledRep(hv) else { return }
        hv.cacheDisplay(in: hv.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        w.orderOut(nil)
    }
}

/// The menu bar item as drawn, on a menu bar colored strip, for the snapshot.
struct MenuBarPreview: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            Image(nsImage: MenuBarImage.render(model.status, settings: model.settings, dark: scheme == .dark))
                .renderingMode(MenuBarMarkState.usesPaletteColors(model.settings.menuBarColor) ? .original : .template)
                .foregroundStyle(Color(nsColor: .labelColor))
            Text(model.status.menuText).monospacedDigit()
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(scheme == .dark ? Color(hex: 0x2A2A2E) : Color(hex: 0xEDEDED))
    }
}

/// Demo days off for the Days off renders (temp TAKTI_HOME only): a holiday feed, a
/// days-off feed whose last sync failed, keyword events from the Mac calendars, a day
/// added in Eevn and one worked anyway.
@MainActor
enum DaysOffFixture {
    static func write(_ model: AppModel) {
        let e = model.engine
        let now = Clock.now()
        var hol = CalendarFeed(id: "fx-company", name: "Company Holidays", role: .holidays)
        hol.lastSyncAt = now.addingTimeInterval(-2 * 3600); hol.lastAttemptAt = hol.lastSyncAt
        hol.days = ["2026-12-25": ["Christmas Day"], "2027-01-01": ["New Year\u{2019}s Day"], "2026-11-26": ["Thanksgiving"]]
        var ooo = CalendarFeed(id: "fx-team", name: "Team OOO", role: .daysOff)
        ooo.lastSyncAt = hol.lastSyncAt; ooo.lastAttemptAt = hol.lastSyncAt
        try? JSON.write([hol, ooo], to: e.paths.feeds)
        e.saveCalendarDaysCache(CalendarDaysCache(days: [
            "2026-12-09": ["PTO (Work)"], "2026-12-24": ["Half day (Work)"],
            "2026-12-28": ["Winter break (Family)"], "2026-12-29": ["Winter break (Family)"],
            "2026-12-30": ["Winter break (Family)"], "2026-12-31": ["Winter break (Family)"],
        ], at: now))
        model.change("fixture") {
            $0.holidayCalendarID = "feed:fx-company"
            $0.daysOff.add("2026-12-18"); $0.dayOffLabels["2026-12-18"] = "Dentist"
            $0.daysOff.workAnyway("2026-12-09")
        }
    }

    /// The error render also shows a days-off feed whose last sync failed.
    static func feedFailed(_ model: AppModel, _ failed: Bool) {
        let path = model.engine.paths.feeds
        guard var feeds = JSON.read([CalendarFeed].self, from: path), let i = feeds.firstIndex(where: { $0.id == "fx-team" }) else { return }
        let now = Clock.now()
        feeds[i].lastSyncAt = now.addingTimeInterval(failed ? -26 * 3600 : -2 * 3600)
        feeds[i].lastAttemptAt = now.addingTimeInterval(failed ? -3600 : -2 * 3600)
        feeds[i].lastError = failed ? "The calendar answered with HTTP 404. The address may have been reset or turned off." : nil
        try? JSON.write(feeds, to: path)
        model.recompute()
    }

    static func hideFeeds(_ model: AppModel) {
        try? JSON.write([CalendarFeed](), to: model.engine.paths.feeds)
        model.engine.saveCalendarDaysCache(CalendarDaysCache(days: [:], at: Clock.now()))
        model.recompute()
    }
}

/// Snapshot aid: two switches, off and on, each resting then hovered.
struct SwitchPair: View {
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                Toggle("", isOn: .constant(false)).toggleStyle(CompSwitchStyle(name: "Example"))
                Toggle("", isOn: .constant(false)).toggleStyle(CompSwitchStyle(hoverID: Hover.forcedID, name: "Example"))
            }
            HStack(spacing: 16) {
                Toggle("", isOn: .constant(true)).toggleStyle(CompSwitchStyle(name: "Example"))
                Toggle("", isOn: .constant(true)).toggleStyle(CompSwitchStyle(hoverID: Hover.forcedID, name: "Example"))
            }
        }
        .labelsHidden()
        .padding(8)
    }
}
