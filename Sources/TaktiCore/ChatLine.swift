import Foundation
import PaceCore

/// The chat and status lines in "Cool to warm B+ vibrant" (Figma, Pace in Claude): one row,
/// "<dot> Claude budget: Today  <cells>|<cells>  $X of $Y  \u{2022}  <pace>", or This month
/// once today is past its allowance. "|" marks where pace says spending should be by now.
/// Elements are two spaces apart; in chat those are no-break spaces, because Markdown folds
/// ordinary runs of spaces into one. The exact numbers (carried over, workdays ahead or
/// behind) stay in the panel and `takti status`; the line keeps to one row in chat.
public enum ChatLine {
    public static func dot(_ s: PaceState) -> String {
        switch s {
        case .behind: return "\u{1F535}"           // blue circle
        case .onPace: return "\u{1F7E3}"           // purple circle
        case .ahead, .farAhead: return "\u{1F534}" // red circle
        }
    }

    public static func square(_ s: PaceState) -> String {
        switch s {
        case .behind: return "\u{1F7E6}"
        case .onPace: return "\u{1F7EA}"
        case .ahead, .farAhead: return "\u{1F7E5}"
        }
    }

    /// Where pace says spending should be by now (the same mark in chat and the terminal).
    static let pin = "|"
    /// The space between elements (two spaces), and between words and "\u{2022}".
    static let gap = "  "
    static let sep = "  \u{2022}  "
    /// The chat form of `gap`: two no-break spaces, which Markdown keeps.
    public static let chatGap = "\u{00A0}\u{00A0}"
    static let white = "\u{2B1C}"
    static let usedUp = "\u{25AB}"

    /// Month row cell for a day's spend against the share.
    public static func monthCell(ratio: Double) -> String {
        ratio < 0.75 ? "\u{1F7E6}" : (ratio >= 1.5 ? "\u{1F7E5}" : "\u{1F7EA}")
    }

    /// The month view shows once today's spend passes today's allowance.
    public static func monthView(_ p: PlanResult) -> Bool { p.overToday && !p.capUsedUp }

    public static func build(plan p: PlanResult, words: Words, pastSpends: [Double], stale: Bool, ageMinutes: Int)
        -> (text: String, row: String?) {
        let d = dot(p.state)
        let cap = Money.whole(Rounded.whole(p.cap))
        var text: String
        var row: String?
        if p.capUsedUp {
            let over = Rounded.whole(p.spendNow) - Rounded.whole(p.cap)
            text = "\(dot(.farAhead)) Claude budget: monthly cap used up, \(Money.whole(over)) over\(sep)resets \(Fmt.reset(words.resetsAt, tz: words.calendar.timeZone))"
        } else if p.beforeFirstWorkday, let next = words.nextWorkday {
            text = "\(dot(.onPace)) Claude budget: new month\(sep)\(Money.whole(Rounded.whole(p.spendNow))) of \(cap)\(sep)next workday \(Fmt.day(next)) (\(Money.whole(Rounded.whole(p.share))))"
        } else if let t = Rounded.today(p) {
            if monthView(p) {
                text = "\(d) Claude budget: \(Money.whole(Rounded.whole(p.spendNow))) of \(cap)\(sep)\(words.shortPaceWords)"
                row = monthRow(p, pastSpends: pastSpends)
            } else {
                text = "\(d) Claude budget: \(Money.whole(t.spent)) of \(Money.whole(t.allowance))\(sep)\(words.shortPaceWords)"
                row = todayRow(p, t)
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

    public static func todayRow(_ p: PlanResult, _ t: Rounded.Today) -> String {
        let c = todayCells(p, t)
        var cells = Array(repeating: square(p.state), count: c.filled) + Array(repeating: white, count: 10 - c.filled)
        cells.insert(pin, at: min(cells.count, c.pin))
        return "Today" + gap + cells.joined()
    }

    public static func monthRow(_ p: PlanResult, pastSpends: [Double]) -> String {
        let share = p.share > 0 ? p.share : 1
        let used = p.futureBudgets.filter { $0 <= 0.005 }.count
        let cells = (pastSpends + [p.spentToday]).map { monthCell(ratio: $0 / share) }
            + [pin]
            + Array(repeating: white, count: p.futureWorkdays.count - used)
            + Array(repeating: usedUp, count: used)
        return "This month" + gap + cells.joined()
    }

    /// The chat line as one row, in the design's order: dot, "Claude budget:", the row, then
    /// the words, with no-break gaps. A line with no row (cap used up, a day off, a new month)
    /// keeps its words.
    public static func oneLine(text: String, row: String?) -> String {
        var line = text
        if let row, let r = text.range(of: " Claude budget: ") {
            line = "\(text[..<r.lowerBound]) Claude budget: \(row)\(gap)\(text[r.upperBound...])"
        }
        return line.replacingOccurrences(of: gap, with: chatGap)
    }

    // MARK: Terminal status line

    static func esc(_ c: RGB) -> String { "\u{1B}[0;38;2;\(c.r);\(c.g);\(c.b)m" }

    /// The terminal status line: the same view in true color, then the line's text.
    public static func statusLine(text: String, plan p: PlanResult, pastSpends: [Double], dark: Bool) -> String {
        guard let r = text.range(of: " Claude budget: ") else { return text }
        let lead = String(text[..<r.lowerBound])
        let rest = String(text[r.upperBound...])
        guard let t = Rounded.today(p), !p.capUsedUp else { return text }
        let un = Palette.unspent(dark: dark)
        var out = ""
        if monthView(p) {
            let scale = Heights.scale(originalShare: p.originalShare, pastSpends: pastSpends)
            out += "\u{1B}[0mThis month\(gap)"
            // Today's cell uses the displayed (rounded) dollars against the displayed share, as the Today row does.
            let todayShown = t.share > 0 ? Double(t.spent) / Double(t.share) * p.share : p.spentToday
            for s in pastSpends + [todayShown] {
                out += esc(Palette.bar(height: Heights.colorHeight(s, originalShare: p.originalShare), line: Heights.colorLine, dark: dark)) + "\u{2589}"
            }
            out += "\u{1B}[0;1m\(pin)"
            let used = p.futureBudgets.filter { $0 <= 0.005 }.count
            out += String(repeating: esc(un) + "\u{2589}", count: p.futureWorkdays.count - used)
            out += String(repeating: esc(un) + "\u{2581}", count: used)
        } else {
            let c = todayCells(p, t)
            let pc = Palette.pace(p.state, dark: dark)
            out += "\u{1B}[0mToday\(gap)"
            for i in 0..<10 {
                if i == c.pin { out += "\u{1B}[0;1m\(pin)" }
                out += esc(i < c.filled ? pc : un) + "\u{2589}"
            }
            // At or past the end of the workday the mark sits after the last cell.
            if c.pin >= 10 { out += "\u{1B}[0;1m\(pin)" }
        }
        return "\(lead) Claude budget: \(out)\u{1B}[0m\(gap)\(rest)"
    }
}
