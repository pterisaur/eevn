import XCTest
import AppKit
@testable import TaktiCore
import PaceCore

/// The six palette schemes: the default keeps the shipped hues, every scheme separates in
/// every color vision with fills at 3:1 and words at 4.5:1, and (with
/// TAKTI_SWATCH_DIR set) a swatch sheet and a contrast and color-vision report.
final class PaletteSchemeTests: XCTestCase {
    /// Phase 1 ends (under, neutral, over), kept for the before and after report.
    static let phase1: [String: (light: [String], dark: [String])] = [
        "blue-purple-red": (["1E5BD8", "7A68A6", "C2184A"], ["6FA0FF", "BBA2DE", "FF5C7C"]),
        "blue-sand-orange": (["2E62C9", "947C5B", "D16100"], ["7AA7F9", "CBB394", "FC9252"]),
        "green-sand-yellow": (["047E39", "947C5B", "B28D04"], ["66BE7B", "CBB394", "FACB39"]),
        "green-sand-purple": (["047E39", "947C5B", "884BC0"], ["66BE7B", "CBB394", "BE85F9"]),
        // Phase 1's teal-tan-red, which green-sand-red replaces.
        "green-sand-red": (["02787D", "947C5B", "C0304C"], ["01BFC6", "CBB394", "FC7182"]),
    ]

    static func ends(_ h: [String]) -> Palette.Ends {
        Palette.Ends(blue: RGB(hex: h[0]), neutral: RGB(hex: h[1]), crimson: RGB(hex: h[2]))
    }

    /// Smallest OKLab distance among under-neutral, neutral-over, under-over and under-ahead,
    /// in one kind of color vision (nil = normal).
    static func visionScore(_ e: Palette.Ends, _ v: Palette.Vision?) -> Double {
        let ahead = Palette.mix(e.neutral, e.crimson, Palette.aheadMix)
        let f: (RGB) -> RGB = { c in v.map { Palette.simulate(c, $0) } ?? c }
        let u = f(e.blue), n = f(e.neutral), o = f(e.crimson), a = f(ahead)
        return [Palette.distance(u, n), Palette.distance(n, o), Palette.distance(u, o), Palette.distance(u, a)].min()!
    }

    func testDefaultSchemeIsTheAppDefault() {
        let s = Palette.scheme(nil)
        XCTAssertEqual(s.id, "blue-purple-red")
        XCTAssertEqual(Palette.scheme("nope").id, "blue-purple-red")
        var changed: [String] = []
        for d in [false, true] {
            let now = s.ends(dark: d), was = Palette.ends(dark: d)
            for (name, a, b) in [("under", now.blue, was.blue), ("neutral", now.neutral, was.neutral), ("over", now.crimson, was.crimson)] {
                // The owner's fills (2026-12-16): purple moved toward magenta, dark blue 8 degrees.
                let tol = name == "neutral" ? 20.0 : 10.0
                XCTAssertEqual(Palette.lch(a).h, Palette.lch(b).h, accuracy: tol, "\(name) hue moved")
                if a != b { changed.append("\(d ? "dark" : "light") \(name)") }
            }
        }
        // The app's default palette now draws the owner's fills (approved 2026-12-16).
        XCTAssertEqual(changed, [])
    }

    func testEverySchemeSeparatesInEveryColorVisionAndFillsReach3To1() {
        for s in Palette.schemes {
            for d in [false, true] {
                let e = s.ends(dark: d), bg = Palette.popoverBackground(dark: d)
                let lowest = ([nil] + Palette.Vision.allCases.map(Optional.some)).map { Self.visionScore(e, $0) }.min()!
                if let known = Palette.colorVisionExceptions["\(s.id) \(d ? "dark" : "light")"] {
                    XCTAssertEqual(lowest, known, accuracy: 0.0015, "\(s.id) exception score moved")
                } else {
                    XCTAssertGreaterThanOrEqual(lowest, 0.12, "\(s.id) dark \(d)")
                }
                for st in [PaceState.behind, .onPace, .ahead, .farAhead] {
                    if !Palette.fillBelow3ByChoice(s.id, st, dark: d) { XCTAssertGreaterThanOrEqual(Palette.contrast(s.pace(st, dark: d), bg), 3, "\(s.id) \(d) \(st) fill") }
                    XCTAssertGreaterThanOrEqual(Palette.contrast(s.paceText(st, dark: d), bg), 4.5, "\(s.id) \(d) \(st) text")
                    XCTAssertEqual(Palette.lch(s.paceText(st, dark: d)).h, Palette.lch(s.pace(st, dark: d)).h, accuracy: 4)
                }
            }
        }
    }

    func testOldIdsResolve() {
        for (old, new) in ["blue-tan-orange": "blue-sand-orange", "green-tan-yellow": "green-sand-yellow",
                           "green-tan-purple": "green-sand-purple", "teal-tan-purple": "green-sand-purple",
                           "teal-sand-purple": "green-sand-purple", "teal-tan-red": "green-sand-red",
                           "teal-sand-red": "green-sand-red"] {
            XCTAssertEqual(Palette.scheme(old).id, new)
            XCTAssertEqual(Palette.scheme(new).id, new)
        }
    }

    /// Each named color has one fill per mode across every scheme that uses it.
    func testOneValuePerNamedColorPerMode() {
        for d in [false, true] {
            var seen: [String: String] = [:]
            for s in Palette.schemes {
                let e = s.ends(dark: d), names = Palette.schemeColorNames[s.id]!
                for (name, c) in zip(names, [e.blue, e.neutral, e.crimson]) {
                    if let prev = seen[name] { XCTAssertEqual(prev, c.hex, "\(name) differs in \(s.id), dark \(d)") }
                    seen[name] = c.hex
                }
            }
            XCTAssertEqual(Set(seen.keys), ["blue", "purple", "red", "green", "leaf", "sand", "gold", "orange"])
        }
    }

    func testNineSchemesWithDistinctIds() {
        XCTAssertEqual(Palette.schemes.map(\.id), ["blue-purple-red", "blue-green-yellow", "blue-sand-orange",
                                                     "green-sand-yellow", "green-sand-purple", "green-sand-red",
                                                     "green-blue-purple", "green-yellow-red", "yellow-orange-red"])
    }

    func testOklchRoundTripsAndStaysInGamut() {
        let c = Palette.oklch(0.6, 0.1, 200)
        let back = Palette.lch(c)
        XCTAssertEqual(back.L, 0.6, accuracy: 0.01)
        XCTAssertEqual(back.h, 200, accuracy: 2)
        // A chroma far outside sRGB is lowered, not clipped per channel (hue holds).
        let y = Palette.oklch(0.5, 0.4, 90)
        XCTAssertEqual(Palette.lch(y).h, 90, accuracy: 3)
    }

    func testCheckMath() {
        XCTAssertEqual(Palette.contrast(RGB(0, 0, 0), RGB(255, 255, 255)), 21, accuracy: 0.01)
        XCTAssertEqual(Palette.distance(RGB(10, 20, 30), RGB(10, 20, 30)), 0)
        // Red and green collapse for deuteranopia.
        let r = Palette.simulate(RGB(220, 40, 40), .deuteranopia), g = Palette.simulate(RGB(40, 160, 40), .deuteranopia)
        XCTAssertLessThan(Palette.distance(r, g), Palette.distance(RGB(220, 40, 40), RGB(40, 160, 40)))
    }

    // MARK: Render (only with TAKTI_SWATCH_DIR)

    func testWriteSwatchSheetAndReport() throws {
        guard let dir = ProcessInfo.processInfo.environment["TAKTI_SWATCH_DIR"] else { return }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try report().write(toFile: dir + "/report.txt", atomically: true, encoding: .utf8)
        try sheet().write(to: URL(fileURLWithPath: dir + "/swatches.png"))
    }

    func report() -> String {
        var out = "Palette checks: phase 1 (before) and now (after). Now = the owner's chosen fills (2026-12-16), one value per named color per mode; red is the rose she kept. Green is her teal-green (green-sand palettes), leaf her plain green (blue-green-yellow). Schemes added after phase 1 show against themselves.\n\n"
        out += "Text: each pace word on the popover background; 4.5:1 is the small-text bar. Before, the words used the fill colors; after, they use a text shade of the same hue (a fill that already reaches 4.5:1 is its own text shade).\n"
        out += "Fills (bars, dots): the owner's picks, shown with their contrast; below 3:1 is her choice. Words are shaded from the fill to reach 4.5:1.\n"
        out += "Color vision: OKLab distance after full-severity simulation (Machado 2009); the smallest of under-neutral, neutral-over, under-over and under-ahead. Under 0.08 = fails, 0.08 to 0.12 = weak, 0.12 and up = ok.\n\n"
        func verdict(_ m: Double) -> String { m < 0.08 ? "FAILS" : (m < 0.12 ? "weak" : "ok") }
        let states = [PaceState.behind, .onPace, .ahead, .farAhead]
        for s in Palette.schemes {
            out += "\(s.name) (\(s.id))\n"
            for d in [false, true] {
                let bg = Palette.popoverBackground(dark: d)
                // A scheme added after phase 1 has no before: it is shown against itself.
                let now = s.ends(dark: d), was = Self.phase1[s.id].map { Self.ends(d ? $0.dark : $0.light) } ?? now
                let wasScheme = PaletteScheme(id: s.id, name: s.name, light: was, dark: was, squares: s.squares, dots: s.dots, emojiGap: nil)
                let mode = d ? "dark " : "light"
                out += "  \(mode) fills before \(was.blue.hex) \(was.neutral.hex) \(was.crimson.hex)  after \(now.blue.hex) \(now.neutral.hex) \(now.crimson.hex)\n"
                let tb = states.map { String(format: "%.1f", Palette.contrast(wasScheme.pace($0, dark: d), bg)) }
                let ta = states.map { String(format: "%.1f", Palette.contrast(s.paceText($0, dark: d), bg)) }
                let texts = states.map { s.paceText($0, dark: d).hex }
                let fills = states.map { String(format: "%.1f", Palette.contrast(s.pace($0, dark: d), bg)) }
                out += "      text behind/on/ahead/far  before \(tb.joined(separator: " / "))  after \(ta.joined(separator: " / "))  (\(texts.joined(separator: " ")))  fills \(fills.joined(separator: " / "))\n"
                if let known = Palette.colorVisionExceptions["\(s.id) \(d ? "dark" : "light")"] {
                    out += String(format: "      exception: lowest %.3f, below the bar with the shared colors (see colorVisionExceptions)\n", known)
                }
                for v in Palette.Vision.allCases {
                    let m0 = Self.visionScore(was, v), m1 = Self.visionScore(now, v)
                    out += String(format: "      %@ before %.3f %@  after %.3f %@\n", v.rawValue.padding(toLength: 13, withPad: " ", startingAt: 0),
                                  m0, verdict(m0).padding(toLength: 5, withPad: " ", startingAt: 0), m1, verdict(m1))
                }
            }
            if let g = s.emojiGap { out += "  emoji: \(s.squares.under)\(s.squares.neutral)\(s.squares.over) \(s.dots.behind)\(s.dots.onPace)\(s.dots.ahead). \(g)\n" }
            else { out += "  emoji: \(s.squares.under)\(s.squares.neutral)\(s.squares.over) \(s.dots.behind)\(s.dots.onPace)\(s.dots.ahead), an exact match.\n" }
            out += "\n"
        }
        return out
    }

    func ns(_ c: RGB) -> NSColor { NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1) }

    func sheet() -> Data {
        let cw: CGFloat = 330, ch: CGFloat = 330, pad: CGFloat = 16, top: CGFloat = 44
        let W = pad + CGFloat(Palette.schemes.count) * (cw + pad), H = top + 2 * (ch + pad) + 150
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * 2), pixelsHigh: Int(H * 2), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: W, height: H)
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        let flip = NSAffineTransform()
        flip.translateX(by: 0, yBy: H)
        flip.scaleX(by: 1, yBy: -1)
        flip.concat()
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: W, height: H).fill()
        func text(_ s: String, _ p: NSPoint, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = .black) {
            let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: p.x, yBy: p.y + a.size().height)
            t.scaleX(by: 1, yBy: -1)
            t.concat()
            a.draw(at: .zero)
            NSGraphicsContext.restoreGraphicsState()
        }
        text("Takti palettes: light (top) and dark (bottom). Sample chart, pace words and the chat line's emoji: Today on pace uses the middle color, Month only the first and third. Sand has no emoji, so sand palettes show on pace in the first color.", NSPoint(x: pad, y: 14), size: 14, weight: .semibold)
        // Sample month: 12 past workdays (times the share), today, 9 ahead.
        let past = [0.55, 1.04, 0.3, 1.43, 1.14, 0.95, 1.89, 0.8, 1.53, 1.24, 0.7, 1.2]
        for (i, s) in Palette.schemes.enumerated() {
            for (row, d) in [false, true].enumerated() {
                let x0 = pad + CGFloat(i) * (cw + pad), y0 = top + CGFloat(row) * (ch + pad)
                let fg = ns(Palette.primaryText(dark: d)), sec = ns(Palette.secondaryText(dark: d))
                ns(Palette.popoverBackground(dark: d)).setFill()
                NSBezierPath(roundedRect: NSRect(x: x0, y: y0, width: cw, height: ch), xRadius: 12, yRadius: 12).fill()
                text(s.name, NSPoint(x: x0 + 14, y: y0 + 12), size: 15, weight: .semibold, color: fg)
                text(d ? "Dark" : "Light", NSPoint(x: x0 + cw - 50, y: y0 + 14), size: 12, color: sec)
                // Ramp: short bar to 1.5x the share.
                let steps = 24
                for k in 0..<steps {
                    let h = Heights.minimum + (30 - Heights.minimum) * Double(k) / Double(steps - 1)
                    ns(s.bar(height: h, line: 20, dark: d)).setFill()
                    NSRect(x: x0 + 14 + CGFloat(k) * 12.6, y: y0 + 42, width: 12.6, height: 12).fill()
                }
                text("under", NSPoint(x: x0 + 14, y: y0 + 56), size: 10, color: sec)
                text("even share", NSPoint(x: x0 + 14 + 12.6 * 16 - 26, y: y0 + 56), size: 10, color: sec)
                text("1.5x", NSPoint(x: x0 + cw - 36, y: y0 + 56), size: 10, color: sec)
                // Chart.
                let base = y0 + 190, unit: CGFloat = 40, bw: CGFloat = 10, gap: CGFloat = 3.5
                let lineY = base - unit
                for (k, r) in (past + [1.7]).enumerated() {
                    let h = max(2, CGFloat(r) * unit)
                    ns(s.bar(height: Double(h), line: Double(unit), dark: d)).setFill()
                    NSBezierPath(roundedRect: NSRect(x: x0 + 14 + CGFloat(k) * (bw + gap), y: base - h, width: bw, height: h), xRadius: 2, yRadius: 2).fill()
                }
                // Today's carry-over block on top of today's bar, then the days ahead.
                let tx = x0 + 14 + 12 * (bw + gap)
                let carry = NSRect(x: tx, y: base - 1.7 * unit - 18, width: bw, height: 16)
                ns(Palette.unspent(dark: d)).setFill()
                NSBezierPath(roundedRect: carry, xRadius: 2, yRadius: 2).fill()
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: carry).addClip()
                ns(Palette.carryStripe(dark: d)).setStroke()
                for k in stride(from: -16.0, to: 16, by: 4) {
                    let p = NSBezierPath()
                    p.move(to: NSPoint(x: carry.minX + k, y: carry.maxY))
                    p.line(to: NSPoint(x: carry.minX + k + 16, y: carry.minY))
                    p.lineWidth = 1.2
                    p.stroke()
                }
                NSGraphicsContext.restoreGraphicsState()
                for k in 0..<9 {
                    ns(Palette.unspent(dark: d)).setFill()
                    NSBezierPath(roundedRect: NSRect(x: tx + CGFloat(k + 1) * (bw + gap), y: base - unit, width: bw, height: unit), xRadius: 2, yRadius: 2).fill()
                }
                let dash = NSBezierPath()
                dash.move(to: NSPoint(x: x0 + 10, y: lineY))
                dash.line(to: NSPoint(x: x0 + cw - 10, y: lineY))
                dash.setLineDash([3, 3], count: 2, phase: 0)
                sec.setStroke()
                dash.lineWidth = 1
                dash.stroke()
                let tick = NSBezierPath()
                tick.move(to: NSPoint(x: tx + bw + gap / 2, y: base - 2.2 * unit))
                tick.line(to: NSPoint(x: tx + bw + gap / 2, y: base + 4))
                tick.lineWidth = 1.5
                fg.setStroke()
                tick.stroke()
                // Pace words and dots.
                let states: [(PaceState, String)] = [(.behind, "1.0 workdays behind pace"), (.onPace, "on pace"),
                                                     (.ahead, "2.1 workdays ahead of pace"), (.farAhead, "far ahead of pace")]
                for (k, (st, w)) in states.enumerated() {
                    let yy = y0 + 204 + CGFloat(k) * 19
                    ns(s.pace(st, dark: d)).setFill()
                    NSBezierPath(ovalIn: NSRect(x: x0 + 14, y: yy + 4, width: 9, height: 9)).fill()
                    text(w, NSPoint(x: x0 + 30, y: yy), size: 13, weight: .medium, color: ns(s.paceText(st, dark: d)))
                    let c = Palette.contrast(s.paceText(st, dark: d), Palette.popoverBackground(dark: d))
                    text(String(format: "%.1f:1", c), NSPoint(x: x0 + cw - 52, y: yy + 1), size: 11, color: c < 4.5 ? .systemRed : sec)
                }
                // Chat line emoji.
                let sq = s.squares, dt = s.dots
                // Today on pace (three colors); Month ahead (first and third colors only).
                let today = "\(dt.onPace) Today \(sq.neutral)\(sq.neutral)\(sq.neutral)|\u{2B1C}\u{2B1C}\u{2B1C}\u{2B1C}"
                let month = "\(dt.ahead) Month \(sq.under)\(sq.under)\(sq.over)\(sq.under)\(sq.over)|\u{2B1C}\u{2B1C}"
                text(today, NSPoint(x: x0 + 14, y: y0 + 286), size: 13, color: fg)
                text(month, NSPoint(x: x0 + 14, y: y0 + 306), size: 13, color: fg)
            }
        }
        // Light-mode candidates from the owner's review: golds and sands, with fill contrast.
        let cy = top + 2 * (ch + pad)
        text("Light-mode fills (contrast on the popover): the owner's picks, 2026-12-16; red is the rose she kept.", NSPoint(x: pad, y: cy), size: 13, weight: .semibold)
        let picks: [(String, String)] = [("337DFD", "blue"), ("AC51FB", "purple"), ("0FB8A4", "green"), ("3EC950", "leaf"),
                                         ("FFC033", "gold"), ("FF8A29", "orange"), ("D3BFA6", "sand"), ("C2184A", "red")]
        for (k, (h, label)) in picks.enumerated() {
            let step = (W - pad) / CGFloat(picks.count), x = pad + CGFloat(k) * step, y = cy + 26
            ns(Palette.popoverBackground(dark: false)).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: step - 12, height: 110), xRadius: 10, yRadius: 10).fill()
            for (b, r) in [0.6, 1.0, 1.4, 0.9, 1.2].enumerated() {
                let hgt = CGFloat(r) * 50
                ns(RGB(hex: h)).setFill()
                NSBezierPath(roundedRect: NSRect(x: x + 14 + CGFloat(b) * 16, y: y + 96 - hgt, width: 11, height: hgt), xRadius: 2, yRadius: 2).fill()
            }
            text("#\(h)", NSPoint(x: x + 104, y: y + 20), size: 13, weight: .semibold)
            text(String(format: "%.2f:1", Palette.contrast(RGB(hex: h), Palette.popoverBackground(dark: false))), NSPoint(x: x + 104, y: y + 40), size: 12)
            text(label, NSPoint(x: x + 104, y: y + 60), size: 11, color: .darkGray)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}
