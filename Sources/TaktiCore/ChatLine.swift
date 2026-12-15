import Foundation
import PaceCore

/// The chat and status lines in "Cool to warm B+ vibrant": "<dot> Claude budget: ..." and
/// one row, Today normally, This month only once today is past its allowance.
/// The reference output is the design script bp.py; ChatLineTests pin it.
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

    static let pin = "\u{1F4CD}"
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
            text = "\(dot(.farAhead)) Claude budget: monthly cap used up, \(Money.whole(over)) over \u{00B7} resets \(Fmt.reset(words.resetsAt, tz: words.calendar.timeZone))"
        } else if p.beforeFirstWorkday, let next = words.nextWorkday {
            text = "\(dot(.onPace)) Claude budget: new month \u{00B7} \(Money.whole(Rounded.whole(p.spendNow))) of \(cap) \u{00B7} next workday \(Fmt.day(next)) (\(Money.whole(Rounded.whole(p.share))))"
        } else if let t = Rounded.today(p) {
            if monthView(p) {
                text = "\(d) Claude budget: \(Money.whole(Rounded.whole(p.spendNow))) of \(cap) this month \u{00B7} \(words.paceWords)"
                row = monthRow(p, pastSpends: pastSpends)
            } else {
                let carry = t.carry > 0 ? " \u{00B7} \(Money.whole(t.carry)) carried over" : ""
                text = "\(d) Claude budget: \(Money.whole(t.spent)) of \(Money.whole(t.allowance)) today\(carry) \u{00B7} \(words.paceWords)"
                row = todayRow(p, t)
            }
        } else if let next = words.nextWorkday {
            text = "\(d) Claude budget: day off \u{00B7} \(Money.whole(Rounded.whole(p.spendNow))) of \(cap) this month \u{00B7} next workday \(Fmt.day(next)) (\(Money.whole(Rounded.whole(p.futureBudgets.first ?? p.share)))) \u{00B7} \(words.paceWords)"
        } else {
            text = "\(d) Claude budget: \(Money.whole(Rounded.whole(p.spendNow))) of \(cap) \u{00B7} month done, resets \(Fmt.reset(words.resetsAt, tz: words.calendar.timeZone))"
        }
        if stale { text += " \u{00B7} reading \(Fmt.age(Double(ageMinutes) * 60).replacingOccurrences(of: " ago", with: "")) old" }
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
        return "Today " + cells.joined(separator: " ")
    }

    public static func monthRow(_ p: PlanResult, pastSpends: [Double]) -> String {
        let share = p.share > 0 ? p.share : 1
        let used = p.futureBudgets.filter { $0 <= 0.005 }.count
        let cells = (pastSpends + [p.spentToday]).map { monthCell(ratio: $0 / share) }
            + [pin]
            + Array(repeating: white, count: p.futureWorkdays.count - used)
            + Array(repeating: usedUp, count: used)
        return "This month " + cells.joined(separator: " ")
    }

    // MARK: Terminal status line

    static func esc(_ c: RGB) -> String { "\u{1B}[0;38;2;\(c.r);\(c.g);\(c.b)m" }

    /// The terminal status line: the same view in true color, then the line's text.
    public static func statusLine(text: String, plan p: PlanResult, pastSpends: [Double], dark: Bool) -> String {
        guard let r = text.range(of: " Claude budget: ") else { return text }
        let lead = String(text[..<r.lowerBound])
        let rest = String(text[r.upperBound...])
        guard let t = Rounded.today(p), !p.capUsedUp else { return "\(lead) Claude budget: \(rest)" }
        let un = Palette.unspent(dark: dark)
        var out = ""
        if monthView(p) {
            let scale = Heights.scale(originalShare: p.originalShare, pastSpends: pastSpends)
            let line = Heights.height(p.share, scale: scale)
            out += "\u{1B}[0mThis month "
            // Today's cell uses the displayed (rounded) dollars against the displayed share, as the Today row does.
            let todayShown = t.share > 0 ? Double(t.spent) / Double(t.share) * p.share : p.spentToday
            for s in pastSpends + [todayShown] {
                out += esc(Palette.bar(height: Heights.height(s, scale: scale), line: line, dark: dark)) + "\u{2589}"
            }
            out += "\u{1B}[0;1m\u{2502}"
            let used = p.futureBudgets.filter { $0 <= 0.005 }.count
            out += String(repeating: esc(un) + "\u{2589}", count: p.futureWorkdays.count - used)
            out += String(repeating: esc(un) + "\u{2581}", count: used)
        } else {
            let c = todayCells(p, t)
            let pc = Palette.pace(p.state, dark: dark)
            out += "\u{1B}[0mToday "
            for i in 0..<10 {
                if i == c.pin { out += "\u{1B}[0;1m\u{2502}" }
                out += esc(i < c.filled ? pc : un) + "\u{2589}"
            }
        }
        return "\(lead) Claude budget \(out)\u{1B}[0m  \(rest)"
    }
}
