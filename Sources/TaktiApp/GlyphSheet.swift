import AppKit
import TaktiCore
import PaceCore
import SwiftUI

/// Test aid: with TAKTI_SMOKE=1 and TAKTI_GLYPHSHEET=<png>, draw every menu bar mark next
/// to "$217" on a menu bar strip, light and dark, at 1x and 2x, plus each mark in the four
/// pace colors, on one sheet; then quit.
@MainActor
enum GlyphSheet {
    static func runIfRequested() -> Bool {
        let env = Env.all
        if let out = env["TAKTI_MENUBARSHEET"] {
            DispatchQueue.main.async {
                writeTemplateSheet(to: out)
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
            ("On pace", MenuBarImage.image(MenuBarImage.glyph, tint: .black, template: true), "$217"),
            ("Before the first reading", MenuBarImage.image(MenuBarImage.glyph, tint: NSColor.black.withAlphaComponent(0.5), template: true), "$0"),
            ("Cap used up", MenuBarImage.capUsedImage(), "$1,000"),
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

    /// One menu bar item: mark, then the amount as the system draws a status item title.
    static func item(_ g: MenuBarImage.Glyph, _ state: PaceState, dark: Bool, scale: CGFloat) -> NSBitmapImageRep {
        let w: CGFloat = 70, h: CGFloat = 24
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1) : NSColor(srgbRed: 0.89, green: 0.89, blue: 0.89, alpha: 1)).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        let img = MenuBarImage.image(g, tint: NSColor(Palette.pace(state, dark: dark)))
        img.draw(in: NSRect(x: 8, y: (h - img.size.height) / 2, width: img.size.width, height: img.size.height))
        let text = NSAttributedString(string: "$217", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular),
            .foregroundColor: dark ? NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1),
        ])
        let ts = text.size()
        text.draw(at: NSPoint(x: 8 + img.size.width, y: (h - ts.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    static func write(to path: String) {
        let glyphs = MenuBarImage.Glyph.allCases
        let states: [PaceState] = [.behind, .onPace, .ahead, .farAhead]
        // Columns: light 1x, light 2x, dark 1x, dark 2x, then the four pace colors at 2x (light).
        let colW: [CGFloat] = [70, 140, 70, 140, 140, 140, 140, 140]
        let rowH: CGFloat = 60, labelW: CGFloat = 120, pad: CGFloat = 14, top: CGFloat = 36
        let W = labelW + colW.reduce(0, +) + pad * CGFloat(colW.count + 1)
        let H = top + rowH * CGFloat(glyphs.count) + pad
        let sheet = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: W, height: H).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.darkGray]
            let heads = ["Light 1x", "Light 2x", "Dark 1x", "Dark 2x", "Behind 2x", "On pace 2x", "Ahead 2x", "Far ahead 2x"]
            var x = labelW + pad
            for (i, hd) in heads.enumerated() {
                NSAttributedString(string: hd, attributes: attrs).draw(at: NSPoint(x: x, y: 12))
                x += colW[i] + pad
            }
            for (r, g) in glyphs.enumerated() {
                let y = top + CGFloat(r) * rowH
                let label = g == MenuBarImage.glyph ? "\(g.name) (default)" : g.name
                NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
                    .draw(at: NSPoint(x: pad, y: y + 18))
                let cells: [NSBitmapImageRep] = [
                    item(g, .onPace, dark: false, scale: 1), item(g, .onPace, dark: false, scale: 2),
                    item(g, .onPace, dark: true, scale: 1), item(g, .onPace, dark: true, scale: 2),
                ] + states.map { item(g, $0, dark: false, scale: 2) }
                var cx = labelW + pad
                for (i, rep) in cells.enumerated() {
                    // Drawn pixel for pixel: a 1x item is 70 x 24, a 2x item 140 x 48.
                    let px = NSSize(width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh))
                    rep.draw(in: NSRect(x: cx, y: y + (rowH - px.height) / 2, width: px.width, height: px.height),
                             from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
                    cx += colW[i] + pad
                }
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
