import AppKit
import TaktiCore
import PaceCore
import SwiftUI

/// Test aid: with TAKTI_SMOKE=1 and TAKTI_GLYPHSHEET=<png>, draw every menu bar mark next
/// to the amount in each state (behind, on pace, ahead, far ahead, out of budget), in color
/// and black and white, light and dark, at 1x and 2x, on one sheet; then quit.
@MainActor
enum GlyphSheet {
    static func runIfRequested() -> Bool {
        let env = Env.all
        if let out = env["TAKTI_CLAUDESHEET"] {
            DispatchQueue.main.async {
                writeClaudeStrip(to: out)
                NSApp.terminate(nil)
            }
            return true
        }
        if let out = env["TAKTI_MENUBARSHEET"] {
            DispatchQueue.main.async {
                writeTemplateSheet(to: out)
                NSApp.terminate(nil)
            }
            return true
        }
        if let out = env["TAKTI_MARKSHEET"] {
            DispatchQueue.main.async {
                writeActualSizeSheets(prefix: out)
                NSApp.terminate(nil)
            }
            return true
        }
        guard let out = env["TAKTI_GLYPHSHEET"] else { return false }
        DispatchQueue.main.async {
            write(to: out)
            NSApp.terminate(nil)
        }
        return true
    }

    /// A menu bar strip as it sits on the author's Mac: CodexBar's Claude item (the same spark,
    /// icon only, as CodexBar shows it by default here) next to Takti's item, between other
    /// status icons. Light and dark bars, each at 1x and 2x.
    static func writeClaudeStrip(to path: String) {
        let bars: [(String, NSColor, NSColor)] = [
            ("Light", NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), NSColor(white: 0, alpha: 0.85)),
            ("Dark", NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1), NSColor(white: 1, alpha: 0.9)),
        ]
        let stripW: CGFloat = 330, stripH: CGFloat = 24, pad: CGFloat = 16, labelW: CGFloat = 70
        let rows: [(String, NSColor, NSColor, CGFloat)] = bars.flatMap { b in [CGFloat(1), 2].map { (b.0 + " \(Int($0))x", b.1, b.2, $0) } }
        let W = labelW + stripW * 2 + pad * 3
        let H = rows.reduce(pad) { $0 + stripH * $1.3 + pad } + 18
        let spark = MenuBarImage.image(.claudeSpark, tint: .black, template: true)
        let sheet = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: W, height: H).fill()
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.darkGray]
            NSAttributedString(string: "Left: CodexBar's Claude mark size (1.4x the old Takti mark, measured from a screenshot). Right: Takti.", attributes: small)
                .draw(at: NSPoint(x: labelW + pad, y: 4))
            var y: CGFloat = 22
            for (name, bg, ink, s) in rows {
                NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
                    .draw(at: NSPoint(x: pad, y: y + stripH * s / 2 - 8))
                let rect = NSRect(x: labelW + pad, y: y, width: stripW * s, height: stripH * s)
                bg.setFill()
                rect.fill()
                var x = rect.minX + 12 * s
                func icon(_ name: String) {
                    if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                        .withSymbolConfiguration(.init(pointSize: 13 * s, weight: .regular)) {
                        let im = tinted(sym, ink)
                        im.draw(in: NSRect(x: x, y: y + (stripH * s - im.size.height) / 2, width: im.size.width, height: im.size.height))
                        x += im.size.width + 14 * s
                    }
                }
                icon("wifi")
                icon("battery.75percent")
                // CodexBar: the spark alone.
                let cbSide = 15.4 * s
                ink.setFill()
                ClaudeSpark.path(in: NSRect(x: x, y: y + (stripH * s - cbSide) / 2, width: cbSide, height: cbSide)).fill()
                x += cbSide + 14 * s
                // Takti: the spark, the 4 pt gap, then the amount.
                let hi = tinted(spark, ink)
                hi.draw(in: NSRect(x: x, y: y + (stripH * s - 16 * s) / 2, width: hi.size.width * s, height: 16 * s))
                x += hi.size.width * s
                let text = NSAttributedString(string: "$217", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 13 * s, weight: .regular), .foregroundColor: ink])
                let ts = text.size()
                text.draw(at: NSPoint(x: x, y: y + (stripH * s - ts.height) / 2))
                x += ts.width + 14 * s
                let clock = NSAttributedString(string: "Tue Dec 15  12:30 PM", attributes: [
                    .font: NSFont.systemFont(ofSize: 13 * s), .foregroundColor: ink])
                clock.draw(at: NSPoint(x: x, y: y + (stripH * s - clock.size().height) / 2))
                y += stripH * s + pad
            }
            return true
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: W, height: H)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        sheet.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// A template image drawn the way the menu bar draws it: its alpha filled with one color.
    nonisolated static func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: img.size, flipped: false) { r in
            img.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
    }

    /// The real menu bar item (MenuBarImage.render) on four bars: light, dark, and two
    /// wallpaper-tinted bars. The mark and the amount get the same content color, as macOS
    /// gives a template image and a status item title. Each cell at 2x.
    static func writeTemplateSheet(to path: String) {
        typealias Bar = (name: String, top: NSColor, bottom: NSColor, ink: NSColor)
        let bars: [Bar] = [
            ("Light menu bar", NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), NSColor(srgbRed: 0.89, green: 0.89, blue: 0.90, alpha: 1), NSColor(white: 0, alpha: 0.85)),
            ("Dark menu bar", NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1), NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1), NSColor(white: 1, alpha: 0.9)),
            ("Blue wallpaper tint", NSColor(srgbRed: 0.20, green: 0.34, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.36, green: 0.27, blue: 0.58, alpha: 1), NSColor(white: 1, alpha: 0.95)),
            ("Warm wallpaper tint", NSColor(srgbRed: 0.98, green: 0.80, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.95, green: 0.68, blue: 0.70, alpha: 1), NSColor(white: 0, alpha: 0.85)),
        ]
        let states: [(String, NSImage, String)] = [
            // Each mark as MenuBarImage.render draws it in black and white: full strength always.
            ("Bars, on pace", MenuBarImage.image(.bars, .onPace, tint: .black, template: true), "$217"),
            ("Logo, no reading yet", MenuBarImage.image(.claudeSpark, .onPace, tint: .black, template: true), "\u{2013}"),
            ("Gauge, out of budget", MenuBarImage.image(.gauge, .out, tint: .black, template: true), "$0"),
            ("Bars, out of budget", MenuBarImage.image(.bars, .out, tint: .black, template: true), "$0"),
        ]
        let cellW: CGFloat = 110, cellH: CGFloat = 24, scale: CGFloat = 2, labelW: CGFloat = 170, pad: CGFloat = 16, top: CGFloat = 34
        let W = labelW + (cellW * scale + pad) * CGFloat(states.count) + pad
        let H = top + (cellH * scale + pad) * CGFloat(bars.count) + pad
        let sheet = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: W, height: H).fill()
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.darkGray]
            for (i, st) in states.enumerated() {
                NSAttributedString(string: st.0 + " (2x)", attributes: small).draw(at: NSPoint(x: labelW + pad + CGFloat(i) * (cellW * scale + pad), y: 10))
            }
            for (r, bar) in bars.enumerated() {
                let y = top + CGFloat(r) * (cellH * scale + pad)
                NSAttributedString(string: bar.name, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
                    .draw(at: NSPoint(x: pad, y: y + 15))
                for (i, st) in states.enumerated() {
                    let x = labelW + pad + CGFloat(i) * (cellW * scale + pad)
                    let rect = NSRect(x: x, y: y, width: cellW * scale, height: cellH * scale)
                    NSGradient(starting: bar.top, ending: bar.bottom)?.draw(in: rect, angle: 0)
                    let img = tinted(st.1, bar.ink)
                    let iw = img.size.width * scale, ih = img.size.height * scale
                    img.draw(in: NSRect(x: x + 10 * scale, y: y + (cellH * scale - ih) / 2, width: iw, height: ih))
                    let text = NSAttributedString(string: st.2, attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 13 * scale, weight: .regular), .foregroundColor: bar.ink])
                    let ts = text.size()
                    text.draw(at: NSPoint(x: x + 10 * scale + iw, y: y + (cellH * scale - ts.height) / 2))
                }
            }
            return true
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: W, height: H)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        sheet.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// TAKTI_MARKSHEET=<prefix>: every mark in every state at actual size, not magnified:
    /// <prefix>-1x.png (one pixel per point) and <prefix>-2x.png (two pixels per point), with
    /// rows for the light and dark menu bar, black and white and palette colors.
    static func writeActualSizeSheets(prefix: String) {
        let states: [(String, MenuBarImage.MarkState)] = [("Behind", .behind), ("On pace", .onPace), ("Ahead", .ahead), ("Far ahead", .farAhead), ("Out", .out)]
        let glyphs = MenuBarImage.Glyph.allCases.filter { $0 != .none }
        let modes: [(String, Bool, Bool)] = [("light, b&w", false, false), ("dark, b&w", true, false), ("light, color", false, true), ("dark, color", true, true)]
        let labelW: CGFloat = 150, cellW: CGFloat = 74, cellH: CGFloat = 26, top: CGFloat = 22
        let W = labelW + cellW * CGFloat(states.count) + 8
        let H = top + cellH * CGFloat(glyphs.count * modes.count) + 8
        for scale in [1, 2] as [CGFloat] {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = NSSize(width: W, height: H)
            var items: [[NSBitmapImageRep]] = []
            for g in glyphs { for m in modes { items.append(states.map { item(g, $0.1, color: m.2, dark: m.1, scale: scale) }) } }
            NSGraphicsContext.saveGraphicsState()
            let ctx = NSGraphicsContext(bitmapImageRep: rep)!
            NSGraphicsContext.current = ctx
            ctx.cgContext.translateBy(x: 0, y: H)
            ctx.cgContext.scaleBy(x: 1, y: -1)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: W, height: H).fill()
            let flipped = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)
            NSGraphicsContext.current = flipped
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.darkGray]
            for (i, st) in states.enumerated() {
                NSAttributedString(string: st.0, attributes: small).draw(at: NSPoint(x: labelW + CGFloat(i) * cellW + 2, y: 6))
            }
            var row = 0
            for g in glyphs {
                for m in modes {
                    let y = top + CGFloat(row) * cellH
                    NSAttributedString(string: "\(g.name), \(m.0)", attributes: small).draw(at: NSPoint(x: 6, y: y + 7))
                    for (i, r) in items[row].enumerated() {
                        r.draw(in: NSRect(x: labelW + CGFloat(i) * cellW, y: y, width: r.size.width, height: r.size.height),
                               from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
                    }
                    row += 1
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(prefix)-\(Int(scale))x.png"))
        }
    }

    /// One menu bar item: mark, then the amount as the system draws a status item title.
    /// `color` draws the mark in the default palette's pace color (out of budget: the far ahead
    /// color); otherwise black and white, the text color, as the template image shows.
    static func item(_ g: MenuBarImage.Glyph, _ state: MenuBarImage.MarkState, color: Bool, dark: Bool, scale: CGFloat) -> NSBitmapImageRep {
        let w: CGFloat = 70, h: CGFloat = 24
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1) : NSColor(srgbRed: 0.89, green: 0.89, blue: 0.89, alpha: 1)).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        let textColor = dark ? NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        let pace: PaceState = {
            switch state {
            case .behind: return .behind
            case .onPace: return .onPace
            case .ahead: return .ahead
            case .farAhead, .out: return .farAhead
            }
        }()
        let tint = color ? NSColor(Theme.palette.pace(pace, dark: dark)) : textColor
        // Unlit parts are a pale tint of the text color, in color mode too.
        let img = MenuBarImage.image(g, state, tint: tint, paleInk: textColor)
        img.draw(in: NSRect(x: 8, y: (h - img.size.height) / 2, width: img.size.width, height: img.size.height))
        let text = NSAttributedString(string: state == .out ? "$0" : "$217", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular), .foregroundColor: textColor,
        ])
        let ts = text.size()
        text.draw(at: NSPoint(x: 8 + img.size.width, y: (h - ts.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Rows: each mark in color and black and white, light and dark. Columns: the five states,
    /// each at 1x and 2x.
    static func write(to path: String) {
        let glyphs = MenuBarImage.Glyph.allCases
        let states = MenuBarImage.MarkState.allCases
        let variants: [(String, Bool, Bool)] = [("Color, light", true, false), ("Color, dark", true, true),
                                                ("B/W, light", false, false), ("B/W, dark", false, true)]
        let colW: [CGFloat] = [70, 140], rowH: CGFloat = 56, labelW: CGFloat = 200, pad: CGFloat = 12, top: CGFloat = 40
        let stateW = colW.reduce(0, +) + pad * 2
        let W = labelW + stateW * CGFloat(states.count) + pad
        let H = top + rowH * CGFloat(glyphs.count * variants.count) + pad * CGFloat(glyphs.count) + pad
        let sheet = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: W, height: H).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.darkGray]
            for (i, st) in states.enumerated() {
                NSAttributedString(string: "\(st.name)  (1x, 2x)", attributes: attrs).draw(at: NSPoint(x: labelW + CGFloat(i) * stateW, y: 14))
            }
            var y = top
            for g in glyphs {
                for v in variants {
                    let label = (g == .bars ? "\(g.name) (default)" : g.name) + "  \(v.0)"
                    NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
                        .draw(at: NSPoint(x: pad, y: y + 18))
                    for (i, st) in states.enumerated() {
                        var cx = labelW + CGFloat(i) * stateW
                        for (k, sc) in [CGFloat(1), 2].enumerated() {
                            let rep = item(g, st, color: v.1, dark: v.2, scale: sc)
                            let px = NSSize(width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh))
                            rep.draw(in: NSRect(x: cx, y: y + (rowH - px.height) / 2, width: px.width, height: px.height),
                                     from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
                            cx += colW[k] + pad
                        }
                    }
                    y += rowH
                }
                y += pad
            }
            return true
        }
        // Save at 1 pixel per point so the 1x and 2x cells keep their real pixel sizes.
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: W, height: H)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        sheet.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
