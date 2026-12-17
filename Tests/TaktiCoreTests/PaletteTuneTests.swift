import XCTest
@testable import TaktiCore
import PaceCore

/// The search behind the retuned fills (only with TAKTI_TUNE set). For each scheme and mode it
/// keeps every end's hue and walks lightness and chroma on a grid, with every fill at least 3:1
/// on the popover background. Pass 1 finds the best reachable color-vision score (the smallest
/// OKLab distance after deuteranopia, protanopia and tritanopia simulation, and in normal vision,
/// over under-neutral, neutral-over, under-over and under-ahead). Pass 2 takes the fills closest
/// to the phase 1 colors that reach min(0.125, best). The best score is the proof when a scheme
/// can't reach "ok" without changing its hues.
final class PaletteTuneTests: XCTestCase {
    struct Cand { let c: RGB; let labs: [(Double, Double, Double)] }

    static let visions: [Palette.Vision?] = [nil, .deuteranopia, .protanopia, .tritanopia]

    func labs(_ c: RGB) -> [(Double, Double, Double)] {
        Self.visions.map { v in Palette.lab(v.map { Palette.simulate(c, $0) } ?? c) }
    }

    func d(_ p: (Double, Double, Double), _ q: (Double, Double, Double)) -> Double {
        ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1) + (p.2 - q.2) * (p.2 - q.2)).squareRoot()
    }

    func cands(_ orig: RGB, chromas: [Double], minC: Double, bg: RGB, maxL: Double = 1, minL: Double = 0) -> [Cand] {
        let h = Palette.lch(orig).h
        var out = [Cand(c: orig, labs: labs(orig))]
        var seen = Set([orig.hex])
        for L in stride(from: 0.30, through: 0.92, by: 0.02) {
            for C in chromas {
                let c = Palette.oklch(L, C, h)
                guard !seen.contains(c.hex), Palette.lch(c).C >= minC, Palette.contrast(c, bg) >= 3, Palette.lch(c).L <= maxL, Palette.lch(c).L >= minL else { continue }
                seen.insert(c.hex)
                out.append(Cand(c: c, labs: labs(c)))
            }
        }
        return out
    }

    /// `free` drops the lightness bounds (chroma floors stay): used only when the bounded search
    /// can't reach 0.125, so a scheme is called weak only when its hues alone can't do better.
    /// `nFix` and `oFix` pin the neutral or the over fill to a color the owner chose by eye; a pinned
    /// fill (and the ahead mix next to it) is exempt from the 3:1 fill check.
    func tune(_ s: PaletteScheme, dark: Bool, free: Bool = false, nFix: RGB? = nil, oFix: RGB? = nil, oMinL: Double = 0) -> (text: String, score: Double) {
        let bg = Palette.popoverBackground(dark: dark), e = s.ends(dark: dark)
        let ends = [0.09, 0.12, 0.15, 0.18, 0.21]
        let isSand = Palette.lch(e.neutral).C < 0.07
        // Under never gets lighter and the neutral never darker; the neutral keeps at least
        // 70% of its chroma (and 0.04), so sand stays sand and purple stays purple.
        let uL = Palette.lch(e.blue).L, nl = Palette.lch(e.neutral)
        let U = cands(e.blue, chromas: ends, minC: 0.08, bg: bg, maxL: free ? 1 : uL + 0.02)
        let N = nFix.map { [Cand(c: $0, labs: labs($0))] } ?? cands(e.neutral, chromas: isSand ? [0.045, 0.06, 0.075] : [0.06, 0.08, 0.10], minC: max(0.04, 0.7 * nl.C), bg: bg, minL: free ? 0 : nl.L - 0.02)
        let O = oFix.map { [Cand(c: $0, labs: labs($0))] } ?? cands(e.crimson, chromas: ends, minC: 0.08, bg: bg, minL: oMinL)
        let exempt = nFix != nil || oFix != nil
        // Ahead fill for every neutral and over pair.
        var A = [[Cand?]](repeating: [Cand?](repeating: nil, count: O.count), count: N.count)
        for (i, n) in N.enumerated() {
            for (j, o) in O.enumerated() {
                let a = Palette.mix(n.c, o.c, Palette.aheadMix)
                if exempt || Palette.contrast(a, bg) >= 3 { A[i][j] = Cand(c: a, labs: labs(a)) }
            }
        }
        func score(_ u: Cand, _ i: Int, _ j: Int, floor: Double) -> Double {
            guard let a = A[i][j] else { return -1 }
            let n = N[i], o = O[j]
            var m = 9.0
            for k in 0..<4 {
                m = min(m, d(u.labs[k], n.labs[k]), d(n.labs[k], o.labs[k]), d(u.labs[k], o.labs[k]), d(u.labs[k], a.labs[k]))
                if m < floor { return m }
            }
            return m
        }
        let original = score(U[0], 0, 0, floor: -1)
        var best = -1.0
        for u in U { for i in N.indices {
            var un = 9.0
            for k in 0..<4 { un = min(un, d(u.labs[k], N[i].labs[k])) }
            if un <= best { continue }
            for j in O.indices { let sc = score(u, i, j, floor: best); if sc > best { best = sc } }
        } }
        let target = min(0.125, best)
        var pick: (Double, Cand, Int, Int, Double)? = nil
        for u in U { let du = d(u.labs[0], U[0].labs[0]); if let p = pick, du >= p.0 { continue }
            for i in N.indices { let dn = du + d(N[i].labs[0], N[0].labs[0]); if let p = pick, dn >= p.0 { continue }
                for j in O.indices {
                    let cost = dn + d(O[j].labs[0], O[0].labs[0])
                    if let p = pick, cost >= p.0 { continue }
                    let sc = score(u, i, j, floor: target)
                    if sc >= target { pick = (cost, u, i, j, sc) }
                }
            }
        }
        guard let p = pick else { return ("\(s.id) \(dark ? "dark" : "light"): no pick\n", -1) }
        func desc(_ c: RGB) -> String { let l = Palette.lch(c); return String(format: "%@ (L %.2f C %.3f h %.0f)", c.hex, l.L, l.C, l.h) }
        return (String(format: "%@ %@%@: original %.3f, best reachable %.3f, picked %.3f\n  under %@\n  neutral %@\n  over %@\n",
                       s.id, dark ? "dark" : "light", free ? " (lightness unbounded)" : "", original, best, p.4,
                       desc(p.1.c), desc(N[p.2].c), desc(O[p.3].c)), p.4)
    }

    /// Light-mode picks from the owner's review: a lighter sand neutral for every sand scheme and a
    /// golden over end for green-sand-yellow (env TAKTI_SAND and TAKTI_GOLD, hex).
    func testTune() throws {
        guard let dir = ProcessInfo.processInfo.environment["TAKTI_TUNE"] else { return }
        let env = ProcessInfo.processInfo.environment
        let bg = Palette.popoverBackground(dark: false)
        func row(_ c: RGB) -> String { let l = Palette.lch(c); return String(format: "  %@ L %.2f C %.3f h %.0f  %.2f:1\n", c.hex, l.L, l.C, l.h, Palette.contrast(c, bg)) }
        var out = "Gold candidates (light)\n"
        for h in ["B48700", "B88B00", "C29200", "CC9A00", "D9A400", "DCA700", "E0AA10"] { out += row(RGB(hex: h)) }
        out += "Sand candidates (light), C 0.055 h 75\n"
        for L in stride(from: 0.66, through: 0.88, by: 0.02) { out += row(Palette.oklch(L, 0.055, 75)) }
        // The owner's review (2026-12-16): a light sand neutral and, for green-sand-yellow, a golden over
        // end. Green-sand-yellow's sand is lighter still, as the gold sits at the same lightness as
        // the other sand. Over ends stay at L 0.44 or more so red and purple keep reading as such;
        // the under end moves instead (teal-sand-red: 0.38, as no red at 0.44 or more gets past 0.113).
        let sand = RGB(hex: env["TAKTI_SAND"] ?? "D3B997"), gtySand = RGB(hex: env["TAKTI_GTYSAND"] ?? "EDD3B0")
        let gold = RGB(hex: env["TAKTI_GOLD"] ?? "DCA700")
        for s in Palette.schemes where s.id.contains("sand") {
            let gty = s.id == "green-sand-yellow"
            let t = tune(s, dark: false, free: true, nFix: gty ? gtySand : sand, oFix: gty ? gold : nil, oMinL: 0.44)
            out += t.text
        }
        try out.write(toFile: dir + "/tune.txt", atomically: true, encoding: .utf8)
    }

    /// Exploration for the owner's picks: score of each sand and gold pair (under free), env TAKTI_EXPLORE.
    func testExplore() throws {
        guard let dir = ProcessInfo.processInfo.environment["TAKTI_EXPLORE"] else { return }
        var out = ""
        let golds = ["B88B00", "C29200", "CC9A00", "D9A400", "DCA700", "E0AA10", "E3B000", "E8B820"]
        for id in ["green-sand-yellow", "teal-sand-purple", "teal-sand-red"] {
            let s = Palette.scheme(id)
            for L in stride(from: 0.78, through: 0.92, by: 0.02) { for C in [0.04, 0.055, 0.07] {
                let sand = Palette.oklch(L, C, 75)
                if id == "green-sand-yellow" {
                    for g in golds {
                        let t = tune(s, dark: false, free: true, nFix: sand, oFix: RGB(hex: g))
                        out += String(format: "%@ sand %@ L %.2f C %.3f gold %@ score %.3f\n", id, sand.hex, L, C, g, t.score)
                    }
                } else {
                    let t = tune(s, dark: false, nFix: sand)
                    out += String(format: "%@ sand %@ L %.2f C %.3f score %.3f  %@\n", id, sand.hex, L, C, t.score,
                                  t.text.components(separatedBy: "\n").filter { $0.contains("over") }.joined())
                }
            } }
        }
        try out.write(toFile: dir + "/explore.txt", atomically: true, encoding: .utf8)
    }

    // MARK: One value per named hue (env TAKTI_UNIFY=<dir>, reads <dir>/unify.txt)

    /// Which named color each scheme uses for under, neutral and over.
    static let roles: [String: [String]] = [
        "blue-purple-red": ["blue", "purple", "red"], "blue-sand-orange": ["blue", "sand", "orange"],
        "green-sand-yellow": ["green", "sand", "gold"], "green-sand-purple": ["green", "sand", "purple"],
        "green-sand-red": ["green", "sand", "red"], "blue-green-yellow": ["blue", "leaf", "gold"],
        "green-blue-purple": ["green", "blue", "purple"], "green-yellow-red": ["green", "gold", "red"], "yellow-orange-red": ["gold", "orange", "red"],
    ]

    /// The pair and vision behind a scheme's lowest score.
    func worst(_ u: RGB, _ n: RGB, _ o: RGB) -> String {
        let a = Palette.mix(n, o, Palette.aheadMix)
        let L = [u, n, o, a].map(labs)
        let names = ["normal", "deuteranopia", "protanopia", "tritanopia"]
        var best = (9.0, "")
        for k in 0..<4 {
            for (i, j, pn) in [(0, 1, "under-neutral"), (1, 2, "neutral-over"), (0, 2, "under-over"), (0, 3, "under-ahead")] {
                let x = d(L[i][k], L[j][k])
                if x < best.0 { best = (x, "\(pn) in \(names[k])") }
            }
        }
        return best.1
    }

    func score(_ u: RGB, _ n: RGB, _ o: RGB) -> Double {
        let a = Palette.mix(n, o, Palette.aheadMix)
        let L = [u, n, o, a].map(labs)
        var m = 9.0
        for k in 0..<4 { m = min(m, d(L[0][k], L[1][k]), d(L[1][k], L[2][k]), d(L[0][k], L[2][k]), d(L[0][k], L[3][k])) }
        return m
    }

    /// unify.txt: "dark" or "light" on the first line, then name=hex lines, then optional
    /// "search=name[,name]" lines. Prints every scheme's score, then for each searched name the
    /// best values on its hue (lightness 0.30 to 0.92, five chromas) by the lowest score of the
    /// schemes that use it, fills at 3:1 unless the name is sand, sandgty or gold in light mode.
    func testUnify() throws {
        guard let dir = ProcessInfo.processInfo.environment["TAKTI_UNIFY"] else { return }
        let lines = try String(contentsOfFile: dir + "/unify.txt", encoding: .utf8).split(separator: "\n").map(String.init)
        let dark = lines[0] == "dark", bg = Palette.popoverBackground(dark: dark)
        var v: [String: RGB] = [:], searches: [String] = []
        for l in lines.dropFirst() {
            let p = l.split(separator: "=").map(String.init)
            guard p.count == 2 else { continue }
            if p[0] == "search" { searches += p[1].split(separator: ",").map(String.init) }
            else if p[1].contains(",") {
                let x = p[1].split(separator: ",").compactMap { Double($0) }
                v[p[0]] = Palette.oklch(x[0], x[1], x[2])
            } else { v[p[0]] = RGB(hex: p[1]) }
        }
        func all(_ v: [String: RGB]) -> [(String, Double)] {
            Self.roles.keys.sorted().compactMap { id in
                let r = Self.roles[id]!
                guard let u = v[r[0]], let n = v[r[1]], let o = v[r[2]] else { return nil }
                return (id, score(u, n, o))
            }
        }
        var out = "\(dark ? "dark" : "light")\n"
        for (k, c) in v.sorted(by: { $0.key < $1.key }) { out += "  \(k) \(c.hex)\n" }
        for (id, sc) in all(v) {
            let r = Self.roles[id]!
            out += String(format: "  %@ %.3f  worst: %@\n", id, sc, worst(v[r[0]]!, v[r[1]]!, v[r[2]]!))
        }
        for name in searches {
            guard let cur = v[name] else { continue }
            let h = Palette.lch(cur).h
            let exempt = !dark && ["sand", "gold"].contains(name)
            var res: [(Double, RGB, String)] = []
            var seen = Set<String>()
            for L in stride(from: 0.30, through: 0.92, by: 0.01) { for C in [0.06, 0.09, 0.12, 0.15, 0.18, 0.21] {
                let c = Palette.oklch(L, C, h)
                guard !seen.contains(c.hex), exempt || Palette.contrast(c, bg) >= 3 else { continue }
                seen.insert(c.hex)
                var w = v; w[name] = c
                let scores = all(w).filter { Self.roles[$0.0]!.contains(name) }
                let m = scores.map(\.1).min() ?? 0
                let lc = Palette.lch(c)
                res.append((m, c, String(format: "L %.2f C %.3f  ", lc.L, lc.C) + scores.map { String(format: "%@ %.3f", $0.0, $0.1) }.joined(separator: ", ")))
            } }
            res.sort { $0.0 > $1.0 }
            out += "search \(name) (now \(cur.hex)):\n"
            // The best few, then the closest to the current value among those reaching 0.125.
            for r in res.prefix(4) { out += String(format: "  %.3f %@ %@\n", r.0, r.1.hex, r.2) }
            let near = res.filter { $0.0 >= 0.125 }.min { d(labs($0.1)[0], labs(cur)[0]) < d(labs($1.1)[0], labs(cur)[0]) }
            if let n = near { out += String(format: "  closest ok: %.3f %@ %@\n", n.0, n.1.hex, n.2) } else { out += "  none reaches 0.125\n" }
        }
        try out.write(toFile: dir + "/unify-out.txt", atomically: true, encoding: .utf8)
    }

    /// Joint search (env TAKTI_JOINT=<dir>, reads <dir>/joint.txt in the unify format): every
    /// pair of shared green (hue 165) and sand (hue 75) values, with each palette's unique color
    /// (orange, gold) picked best for that pair. Ranks by the lowest score over the schemes
    /// listed on a "count=" line (default all), and prints the top results.
    func testJoint() throws {
        guard let dir = ProcessInfo.processInfo.environment["TAKTI_JOINT"] else { return }
        let lines = try String(contentsOfFile: dir + "/joint.txt", encoding: .utf8).split(separator: "\n").map(String.init)
        let dark = lines[0] == "dark", bg = Palette.popoverBackground(dark: dark)
        var v: [String: RGB] = [:], count = Array(Self.roles.keys)
        for l in lines.dropFirst() {
            let p = l.split(separator: "=").map(String.init)
            guard p.count == 2 else { continue }
            if p[0] == "count" { count = p[1].split(separator: ",").map(String.init) } else { v[p[0]] = RGB(hex: p[1]) }
        }
        func grid(_ h: Double, _ cs: [Double], exempt: Bool) -> [RGB] {
            var out: [RGB] = [], seen = Set<String>()
            for L in stride(from: 0.30, through: 0.92, by: 0.02) { for C in cs {
                let c = Palette.oklch(L, C, h)
                if !seen.contains(c.hex), exempt || Palette.contrast(c, bg) >= 3 { seen.insert(c.hex); out.append(c) }
            } }
            return out
        }
        let greens = grid(165, [0.09, 0.12, 0.15], exempt: false)
        let sands = grid(75, [0.04, 0.055, 0.07], exempt: !dark)
        let oranges = grid(Palette.lch(v["orange"]!).h, [0.12, 0.15, 0.18], exempt: false)
        let golds = grid(Palette.lch(v["gold"]!).h, [0.10, 0.13, 0.16], exempt: !dark)
        var res: [(Double, String)] = []
        for g in greens { for s in sands {
            var sc: [String: Double] = [:]
            sc["blue-purple-red"] = score(v["blue"]!, v["purple"]!, v["red"]!)
            sc["green-sand-purple"] = score(g, s, v["purple"]!)
            sc["green-sand-red"] = score(g, s, v["red"]!)
            var bo = (0.0, RGB(0, 0, 0)), bg2 = (0.0, RGB(0, 0, 0))
            for o in oranges { let x = score(v["blue"]!, s, o); if x > bo.0 { bo = (x, o) } }
            for o in golds { let x = score(g, s, o); if x > bg2.0 { bg2 = (x, o) } }
            sc["blue-sand-orange"] = bo.0
            sc["green-sand-yellow"] = bg2.0
            let m = count.map { sc[$0] ?? 9 }.min()!
            let desc = String(format: "green %@ sand %@ orange %@ gold %@  ", g.hex, s.hex, bo.1.hex, bg2.1.hex)
                + sc.sorted { $0.key < $1.key }.map { String(format: "%@ %.3f", $0.key, $0.value) }.joined(separator: ", ")
            res.append((m, desc))
        } }
        res.sort { $0.0 > $1.0 }
        let out = res.prefix(8).map { String(format: "%.3f  %@", $0.0, $0.1) }.joined(separator: "\n")
        try out.write(toFile: dir + "/joint-out.txt", atomically: true, encoding: .utf8)
    }
}
