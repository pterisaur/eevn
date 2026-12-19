import Foundation
import PaceCore

/// The chat and status lines in "Cool to warm B+ vibrant" (the approved chat line comp): one row,
/// "<dot> Claude budget:  Today  <cells>|<cells>  $X of $Y  \u{2022}  <pace>", or Month
/// once today is past its allowance. "|" marks where pace says spending should be by now.
/// Elements are two spaces apart; in chat those are no-break spaces, because Markdown folds
/// ordinary runs of spaces into one. The exact numbers (carried over, workdays ahead or
/// behind) stay in the panel and `eevn status`; the line keeps to one row in chat.
public enum ChatLine {
    /// The leading dot. Three colors, like the Today row's cells; with the Month row it keeps
    /// two (on pace shows the first color), like the Month row's cells (the owner, 2026-12-17).
    /// Each palette has its own emoji (`PaletteScheme.dots`, `.squares`); the sand palettes have
    /// no sand emoji, so their on pace shows the first color.
    public static func dot(_ s: PaceState, month: Bool = false, scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        switch s {
        case .behind: return scheme.dots.behind
        case .onPace: return month ? scheme.dots.behind : scheme.dots.onPace
        case .ahead, .farAhead: return scheme.dots.ahead
        }
    }

    /// The Today row's cell: the only emoji with the middle color (the owner, 2026-12-17). The
    /// dot and the Month row keep two colors.
    public static func square(_ s: PaceState, scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        switch s {
        case .behind: return scheme.squares.under
        case .onPace: return scheme.squares.neutral
        case .ahead, .farAhead: return scheme.squares.over
        }
    }

    /// Where pace says spending should be by now (the same mark in chat and the terminal).
    static let pin = "|"
    /// The space between elements (two spaces), and between words and "\u{2022}".
    static let gap = "  "
    static let sep = "  \u{2022}  "
    /// Monospaced output (the terminal status line and CLI) gives "\u{2022}" one space on each
    /// side; proportional chat text keeps `sep`.
    static let monoSep = " \u{2022} "
    /// A line for monospaced output: every `sep` as `monoSep`.
    public static func monospaced(_ s: String) -> String { s.replacingOccurrences(of: sep, with: monoSep) }
    /// The chat form of `gap`: two no-break spaces, which Markdown keeps.
    public static let chatGap = "\u{00A0}\u{00A0}"
    static let white = "\u{2B1C}"
    /// A day the overspend took off the end of the month: an empty outline, never filled (the
    /// owner, 2026-12-17), as wide as the emoji squares. No hollow square comes at emoji width,
    /// so it is the text square "\u{25A2}" with two thin spaces each side: 21.35 pt against the
    /// emoji's 21 pt at 15 pt (19.01 vs 19 at 13 pt, 23.53 vs 23 at 17 pt) in the system font.
    public static let usedUp = "\u{2009}\u{2009}\u{25A2}\u{2009}\u{2009}"
    /// The same day in a terminal: the square plus a space, two columns like an emoji square
    /// (thin spaces take a whole column each there).
    public static let usedUpTerminal = "\u{25A2} "
    /// The line for a terminal: used-up days as `usedUpTerminal`.
    public static func terminalForm(_ s: String) -> String {
        monospaced(s.replacingOccurrences(of: usedUp, with: usedUpTerminal))
    }

    /// Month row cell for a day's spend against the share: blue unless the day ran far ahead
    /// (1.5x the share or more), which is red. No middle color in emoji.
    public static func monthCell(ratio: Double, scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        ratio >= 1.5 ? scheme.squares.over : scheme.squares.under
    }

    /// The month view shows once today's spend passes today's allowance.
    public static func monthView(_ p: PlanResult) -> Bool { p.overToday && !p.capUsedUp }

    public static func build(plan p: PlanResult, words: Words, pastSpends: [Double], stale: Bool, ageMinutes: Int,
                             scheme: PaletteScheme = Palette.scheme(nil))
        -> (text: String, row: String?) {
        let d = dot(p.state, scheme: scheme)
        let cap = Money.whole(Rounded.whole(p.cap))
        var text: String
        var row: String?
        if p.capUsedUp {
            let over = Rounded.whole(p.spendNow) - Rounded.whole(p.cap)
            text = "\(dot(.farAhead, scheme: scheme)) Claude budget: monthly cap used up, \(Money.whole(over)) over\(sep)resets \(Fmt.reset(words.resetsAt, tz: words.calendar.timeZone))"
        } else if p.beforeFirstWorkday, let next = words.nextWorkday {
            text = "\(dot(.onPace, scheme: scheme)) Claude budget: new month\(sep)\(Money.whole(Rounded.whole(p.spendNow))) of \(cap)\(sep)next workday \(Fmt.day(next)) (\(Money.whole(Rounded.whole(p.share))))"
        } else if let t = Rounded.today(p) {
            if monthView(p) {
                row = monthRow(p, pastSpends: pastSpends, scheme: scheme)
                text = fitted(dot(p.state, month: true, scheme: scheme), Rounded.whole(p.spendNow), Rounded.whole(p.cap), words.shortPaceWords, row: row!)
            } else {
                row = todayRow(p, t, scheme: scheme)
                text = fitted(d, t.spent, t.allowance, words.shortPaceWords, row: row!)
            }
        } else if let next = words.nextWorkday {
            text = "\(d) Claude budget: day off\(sep)\(Money.whole(Rounded.whole(p.spendNow))) of \(cap) this month\(sep)next workday \(Fmt.day(next)) (\(Money.whole(Rounded.whole(p.futureBudgets.first ?? p.share))))\(sep)\(words.shortPaceWords)"
        } else {
            text = "\(d) Claude budget: \(Money.whole(Rounded.whole(p.spendNow))) of \(cap)\(sep)month done, resets \(Fmt.reset(words.resetsAt, tz: words.calendar.timeZone))"
        }
        if stale { text += "\(sep)reading \(Fmt.age(Double(ageMinutes) * 60).replacingOccurrences(of: " ago", with: "")) old" }
        return (text, row)
    }

    /// Python's round(): half to even.
    static func pyRound(_ x: Double) -> Int { Int(x.rounded(.toNearestOrEven)) }

    /// Cells filled for spend so far (0...10) and where the pin goes.
    static func todayCells(_ p: PlanResult, _ t: Rounded.Today) -> (filled: Int, pin: Int) {
        let n = t.allowance > 0 ? min(10, pyRound(Double(t.spent) / Double(t.allowance) * 10)) : 10
        return (max(0, n), pyRound(p.dayFraction * 10))
    }

    public static func todayRow(_ p: PlanResult, _ t: Rounded.Today, scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        let c = todayCells(p, t)
        var cells = Array(repeating: square(p.state, scheme: scheme), count: c.filled) + Array(repeating: white, count: 10 - c.filled)
        cells.insert(pin, at: min(cells.count, c.pin))
        return "Today" + gap + cells.joined()
    }

    public static func monthRow(_ p: PlanResult, pastSpends: [Double], scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        let share = p.share > 0 ? p.share : 1
        let used = p.futureBudgets.filter { $0 <= 0.005 }.count
        let b = monthBuckets(done: pastSpends + [p.spentToday],
                             future: Array(repeating: false, count: p.futureWorkdays.count - used) + Array(repeating: true, count: used))
        let cells = b.done.map { monthCell(ratio: $0 / share, scheme: scheme) } + [pin] + b.future.map { $0 ? usedUp : white }
        return "Month" + gap + cells.joined()
    }

    /// The month row has at most this many cells (the Today row has 10).
    public static let monthCells = 10

    /// Splits `n` days into `k` runs of equal length (longer runs first), as run lengths.
    static func runs(_ n: Int, _ k: Int) -> [Int] {
        guard k > 0, n > 0 else { return [] }
        let k = min(k, n)
        return (0..<k).map { n / k + ($0 < n % k ? 1 : 0) }
    }

    /// The month's workdays in at most `monthCells` cells: each cell is an equal slice of the
    /// days, the days so far (`done`, spend per day, today last) averaged, the days ahead
    /// (`future`, true when a day's budget is used up) shown used up only when all of its
    /// days are. "|" stays between them, at now.
    public static func monthBuckets(done: [Double], future: [Bool]) -> (done: [Double], future: [Bool]) {
        let n = done.count + future.count
        guard n > monthCells else { return (done, future) }
        var kDone = max(1, Int((Double(monthCells) * Double(done.count) / Double(n)).rounded()))
        if !future.isEmpty { kDone = min(kDone, monthCells - 1) }
        kDone = min(kDone, done.count)
        let kFuture = min(future.count, monthCells - kDone)
        var i = 0
        let d = runs(done.count, kDone).map { len -> Double in
            defer { i += len }
            return done[i..<(i + len)].reduce(0, +) / Double(len)
        }
        i = 0
        let f = runs(future.count, kFuture).map { len -> Bool in
            defer { i += len }
            return future[i..<(i + len)].allSatisfy { $0 }
        }
        return (d, f)
    }

    /// The chat width target, in columns (an emoji counts as 2): about one row of the Claude
    /// app's chat at its default width.
    public static let widthTarget = 80

    /// Columns a line takes, counting each emoji as 2.
    public static func columns(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { n, u in
            let v = u.value
            if v == 0x2009 { return n }  // thin spaces only pad the used-up square
            return n + ((v >= 0x1F300 && v <= 0x1FAFF) || v == 0x2B1C || v == 0x25A2 ? 2 : 1)
        }
    }

    /// Large amounts in thousands, rounded half up with integer math on whole dollars:
    /// $1,050 is "$1.1k", $1,250 is "$1.3k". Below $9,950 one decimal; from $9,950 (which
    /// would round to 10.0) whole thousands: "$10k", "$12k".
    public static func kilo(_ n: Int) -> String {
        let sign = n < 0 ? "-" : ""
        let m = abs(n)
        let tenths = (m + 50) / 100
        if tenths < 100 { return "\(sign)$\(tenths / 10).\(tenths % 10)k" }
        return "\(sign)$\((m + 500) / 1000)k"
    }

    /// "<dot> Claude budget: $X of $Y  •  <pace>", in thousands only when the whole chat line
    /// would otherwise be wider than `widthTarget`.
    static func fitted(_ d: String, _ spent: Int, _ of: Int, _ pace: String, row: String) -> String {
        let full = "\(d) Claude budget: \(Money.whole(spent)) of \(Money.whole(of))\(sep)\(pace)"
        guard columns(oneLine(text: full, row: row)) > widthTarget, max(spent, of) >= 1000 else { return full }
        return "\(d) Claude budget: \(kilo(spent)) of \(kilo(of))\(sep)\(pace)"
    }

    /// The chat line as one row, in the design's order: dot, "Claude budget:", the row, then
    /// the words, with no-break gaps. A line with no row (cap used up, a day off, a new month)
    /// keeps its words.
    public static func oneLine(text: String, row: String?) -> String {
        var line = text
        if let row, let r = text.range(of: " Claude budget: ") {
            line = "\(text[..<r.lowerBound]) Claude budget:\(gap)\(row)\(gap)\(text[r.upperBound...])"
        }
        return line.replacingOccurrences(of: gap, with: chatGap)
    }

    // MARK: Terminal status line

    static func esc(_ c: RGB) -> String { "\u{1B}[0;38;2;\(c.r);\(c.g);\(c.b)m" }

    /// The terminal status line: the same view in true color, then the line's text.
    public static func statusLine(text: String, plan p: PlanResult, pastSpends: [Double], dark: Bool,
                                  scheme: PaletteScheme = Palette.scheme(nil)) -> String {
        monospaced(statusLineBody(text: text, plan: p, pastSpends: pastSpends, dark: dark, scheme: scheme))
    }

    static func statusLineBody(text: String, plan p: PlanResult, pastSpends: [Double], dark: Bool,
                               scheme: PaletteScheme) -> String {
        guard let r = text.range(of: " Claude budget: ") else { return text }
        let lead = String(text[..<r.lowerBound])
        let rest = String(text[r.upperBound...])
        guard let t = Rounded.today(p), !p.capUsedUp else { return text }
        let un = Palette.unspent(dark: dark)
        var out = ""
        if monthView(p) {
            let scale = Heights.scale(originalShare: p.originalShare, pastSpends: pastSpends)
            out += "\u{1B}[0mMonth\(gap)"
            // Today's cell uses the displayed (rounded) dollars against the displayed share, as the Today row does.
            let todayShown = t.share > 0 ? Double(t.spent) / Double(t.share) * p.share : p.spentToday
            let used = p.futureBudgets.filter { $0 <= 0.005 }.count
            let b = monthBuckets(done: pastSpends + [todayShown],
                                 future: Array(repeating: false, count: p.futureWorkdays.count - used) + Array(repeating: true, count: used))
            for s in b.done {
                out += esc(scheme.bar(height: Heights.colorHeight(s, originalShare: p.originalShare), line: Heights.colorLine, dark: dark)) + "\u{2589}"
            }
            out += "\u{1B}[0;1m\(pin)"
            for u in b.future { out += esc(un) + (u ? "\u{2581}" : "\u{2589}") }
        } else {
            let c = todayCells(p, t)
            let pc = scheme.pace(p.state, dark: dark)
            out += "\u{1B}[0mToday\(gap)"
            for i in 0..<10 {
                if i == c.pin { out += "\u{1B}[0;1m\(pin)" }
                out += esc(i < c.filled ? pc : un) + "\u{2589}"
            }
            // At or past the end of the workday the mark sits after the last cell.
            if c.pin >= 10 { out += "\u{1B}[0;1m\(pin)" }
        }
        return "\(lead) Claude budget:\(gap)\(out)\u{1B}[0m\(gap)\(rest)"
    }
}
