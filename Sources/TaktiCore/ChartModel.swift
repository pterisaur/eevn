import Foundation
import PaceCore

/// One workday bar in the popover's daily chart. Days off are not bars.
public struct ChartDay: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case past, today, future }

    public var id: String { date }
    public var date: String
    public var kind: Kind
    /// The bar's height in points (2...52; the scale includes today, so nothing exceeds the top).
    public var height: Double
    /// Today: the plan share's height (the carryover sits above it).
    public var shareHeight: Double
    /// Today: how far the spend fills the column from the bottom, in points.
    public var fillHeight: Double
    /// The height the color is taken from, on the fixed color scale (today: its spend so far).
    /// Compare it with `ChartModel.colorLine`, never with the drawn line.
    public var colorHeight: Double
    public var dollars: Double
    public var estimated: Bool
    public var noReading: Bool
    /// A future day emptied by the end-of-month shrink (a flat 1 pt line).
    public var empty: Bool
    /// The bar's text: the popover's caption while hovered, and its VoiceOver label.
    public var tooltip: String
}

public struct ChartModel: Equatable, Sendable {
    public var days: [ChartDay]
    /// Dollars at the chart top (52 pt).
    public var scale: Double
    /// The even-share line's height in points: the month's original plan share (cap / workdays,
    /// half days counted). A re-pace never moves it; only a change of workdays does.
    public var lineHeight: Double
    /// The even-share line on the fixed color scale; bar colors are read against it.
    public var colorLine: Double = Heights.colorLine

    /// True when every bar with a reading (past, today's column and the future plan bars) tops
    /// out exactly at the even-share line, within half a point: the empty state, a new month and
    /// a month spent exactly to plan. Bars drawn over the line would hide it, so it is then drawn
    /// in front of them.
    public var lineInFront: Bool {
        let bars = days.filter { !$0.noReading }
        return !bars.isEmpty && bars.allSatisfy { abs($0.height - lineHeight) < 0.5 }
    }

    /// Arrow-key movement between days: from the current day (today when none is
    /// selected), one step left or right, stopping at the first and last day.
    public func step(from current: Int?, by delta: Int) -> Int? {
        guard !days.isEmpty else { return nil }
        let start = current ?? days.firstIndex { $0.kind == .today } ?? 0
        return max(0, min(days.count - 1, start + delta))
    }

    /// What VoiceOver reads for one bar: the tooltip text, plus ", today" on the today bar.
    public func accessibilityLabel(_ i: Int) -> String {
        let d = days[i]
        var s = d.tooltip
        if d.kind == .today { s += ", today" }
        return s
    }

    public static func build(plan p: PlanResult, series: [DayPoint]) -> ChartModel {
        let byDate = Dictionary(series.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let past = p.pastWorkdays.map { d -> (String, DayPoint?) in (d, byDate[d]) }
        let todayTop = p.isWorkday ? max(p.allowance ?? 0, p.spentToday) : 0
        let scale = Heights.scale(originalShare: p.originalShare, pastSpends: past.map { $0.1?.dollars ?? 0 }, today: todayTop)
        let h = { (d: Double) in Heights.height(d, scale: scale) }
        let line = p.originalShare / scale * Heights.top
        let ch = { (d: Double) in Heights.colorHeight(d, originalShare: p.originalShare) }
        var out: [ChartDay] = []
        // The date, plus "half day" on a half day.
        let day = { (d: String) in Fmt.day(d) + (p.weight(d) < 1 ? " \u{2022} half day" : "") }

        for (d, pt) in past {
            let dollars = pt?.dollars ?? 0
            let none = pt == nil || pt!.noReading
            let est = pt?.estimated ?? false
            let tip: String
            if none { tip = "\(day(d)) \u{2022} no reading" }
            // Estimates are marked only in the words, never in the bar.
            else if est { tip = "\(day(d)) \u{2022} \(Money.whole(Rounded.whole(dollars))) (est.)" }
            else { tip = "\(day(d)) \u{2022} \(Money.full(dollars))" }
            let ht = none ? Heights.minimum : h(dollars)
            out.append(ChartDay(date: d, kind: .past, height: ht, shareHeight: ht, fillHeight: ht,
                                colorHeight: none ? Heights.minimum : ch(dollars),
                                dollars: dollars, estimated: est && !none, noReading: none, empty: false, tooltip: tip))
        }

        if p.isWorkday, let allowance = p.allowance, let share = p.todayShare, let t = Rounded.today(p) {
            let spent = p.spentToday
            let column = spent > allowance ? h(spent) : max(Heights.minimum, allowance / scale * Heights.top)
            let fill = min(column, spent / scale * Heights.top)
            let date = p.today
            var tip = "\(day(date)) \u{2022} \(Money.whole(t.spent)) of \(Money.whole(t.allowance)) so far"
            if t.carry > 0 { tip = "\(day(date)) \u{2022} \(Money.whole(t.share)) + \(Money.whole(t.carry)) carried over" }
            out.append(ChartDay(date: date, kind: .today, height: column, shareHeight: share / scale * Heights.top,
                                fillHeight: fill, colorHeight: ch(spent), dollars: spent, estimated: false,
                                noReading: false, empty: false, tooltip: tip))
        }

        for (i, d) in p.futureWorkdays.enumerated() {
            let budget = i < p.futureBudgets.count ? p.futureBudgets[i] : p.futureShare
            let ht = Heights.futureHeight(budget, scale: scale)
            // A half day's full budget is half the share.
            let full = p.futureShare * p.weight(d)
            let shareW = Money.whole(Rounded.whole(full))
            let tip: String
            if budget <= 0.005 { tip = "\(day(d)) \u{2022} no budget left" }
            else if budget < full - 0.005 {
                tip = "\(day(d)) \u{2022} \(Money.whole(Rounded.whole(budget))) of \(shareW) left"
            } else { tip = "\(day(d)) \u{2022} \(shareW) plan" }
            out.append(ChartDay(date: d, kind: .future, height: ht, shareHeight: ht, fillHeight: 0, colorHeight: ch(budget),
                                dollars: budget, estimated: false, noReading: false, empty: budget <= 0.005, tooltip: tip))
        }
        return ChartModel(days: out, scale: scale, lineHeight: line)
    }
}
