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
    /// Weekly: the weekday under the bar, and a day before an early reset, drawn faded.
    public var label: String? = nil
    public var faded = false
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
    /// First run: gray stand-in bars before the cap is known (the legend still shows both keys).
    public var placeholder = false
    /// A week of a weekly limit: wider spaced bars with their weekdays.
    public var weekly = false

    /// The first-run chart from the comp: one gray bar per counted workday, all at the
    /// even-share line (so the line is drawn in front), today's column empty and gray.
    public static func placeholder(days: [String], today: String?) -> ChartModel {
        let line = 24.0 // the comp's bar height, 24 of 52 pt
        let out = days.map { d -> ChartDay in
            let isToday = d == today
            return ChartDay(date: d, kind: isToday ? .today : .future, height: line, shareHeight: line, fillHeight: 0,
                            colorHeight: 0, dollars: 0, estimated: false, noReading: false, empty: false,
                            tooltip: "\(Fmt.day(d)) \u{2022} no reading yet")
        }
        var m = ChartModel(days: out, scale: 1, lineHeight: line)
        m.placeholder = true
        return m
    }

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
        // Days before an early reset stay in the chart, faded, and no longer count.
        let gone = series.filter { $0.beforeReset == true && $0.isWorkday }.map(\.date)
        let past = (gone + p.pastWorkdays).map { d -> (String, DayPoint?) in (d, byDate[d]) }
        let amt = Amount(p)
        let todayTop = p.isWorkday ? max(p.allowance ?? 0, p.spentToday) : 0
        let scale = Heights.scale(originalShare: p.weekShare ?? p.originalShare, pastSpends: past.map { $0.1?.dollars ?? 0 }, today: todayTop)
        let h = { (d: Double) in Heights.height(d, scale: scale) }
        let line = p.originalShare / scale * Heights.top
        let ch = { (d: Double) in Heights.colorHeight(d, originalShare: p.originalShare) }
        // On a week, a day cut short by a reset is colored against its own share.
        let own = { (d: Double, w: Double) in p.isWeekly && w > 0 ? d / w : d }
        var out: [ChartDay] = []
        // The date, plus "half day" on a half day.
        let day = { (d: String) in Fmt.day(d) + ((p.halfDays ?? []).contains(d) ? " \u{2022} half day" : "") }

        for (d, pt) in past {
            let dollars = pt?.dollars ?? 0
            let none = pt == nil || pt!.noReading
            let est = pt?.estimated ?? false
            var tip: String
            if none { tip = "\(day(d)) \u{2022} no reading" }
            // Estimates are marked only in the words, never in the bar.
            else {
                tip = "\(day(d)) \u{2022} \(p.isWeekly ? Words.ofWeek(dollars) : est ? amt.whole(dollars) : amt.full(dollars))"
                if est { tip += " (est.)" }
                if pt?.beforeReset == true { tip += " \u{2022} before the reset" }
                else if !p.isWeekly, p.cap > 0, dollars >= 0.005 { tip += " \u{2022} \(Int((dollars / p.cap * 100).rounded()))% of cap" }
            }
            let ht = none ? Heights.minimum : h(dollars)
            out.append(ChartDay(date: d, kind: .past, height: ht, shareHeight: ht, fillHeight: ht,
                                colorHeight: none ? Heights.minimum : ch(own(dollars, pt?.weight ?? p.weight(d))),
                                dollars: dollars, estimated: est && !none, noReading: none, empty: false, tooltip: tip))
            if pt?.beforeReset == true { out[out.count - 1].faded = true }
        }

        if p.isWorkday, let allowance = p.allowance, let share = p.todayShare, let t = Rounded.today(p) {
            let spent = p.spentToday
            let column = spent > allowance ? h(spent) : max(Heights.minimum, allowance / scale * Heights.top)
            let fill = min(column, spent / scale * Heights.top)
            let date = p.today
            var tip = "\(day(date)) \u{2022} \(amt.whole(t.spent)) of \(amt.whole(t.allowance)) so far"
            if p.isWeekly { tip = "\(day(date)) \u{2022} \(Words.todayUsed(p))% of today used" }
            else if t.carry > 0 { tip = "\(day(date)) \u{2022} \(amt.whole(t.share)) + \(amt.whole(t.carry)) carried over" }
            out.append(ChartDay(date: date, kind: .today, height: column, shareHeight: share / scale * Heights.top,
                                fillHeight: fill, colorHeight: ch(own(spent, p.todayWeight)), dollars: spent, estimated: false,
                                noReading: false, empty: false, tooltip: tip))
        }

        for (i, d) in p.futureWorkdays.enumerated() {
            let budget = i < p.futureBudgets.count ? p.futureBudgets[i] : p.futureShare
            let ht = Heights.futureHeight(budget, scale: scale)
            // A half day's full budget is half the share.
            let full = p.futureShare * p.weight(d)
            let shareW = amt.whole(Rounded.whole(full))
            let tip: String
            let short = budget < full - 0.005
            if budget <= 0.005 { tip = "\(day(d)) \u{2022} no budget left" }
            else if p.isWeekly { tip = "\(day(d)) \u{2022} \(Words.ofWeek(budget)) \(short ? "left" : "planned")" }
            else if short {
                tip = "\(day(d)) \u{2022} \(amt.whole(Rounded.whole(budget))) of \(shareW) left"
            } else { tip = "\(day(d)) \u{2022} \(shareW) plan" }
            out.append(ChartDay(date: d, kind: .future, height: ht, shareHeight: ht, fillHeight: 0, colorHeight: ch(budget),
                                dollars: budget, estimated: false, noReading: false, empty: budget <= 0.005, tooltip: tip))
        }
        if p.isWeekly { for i in out.indices { out[i].label = Fmt.weekday(out[i].date) } }
        var m = ChartModel(days: out, scale: scale, lineHeight: line)
        m.weekly = p.isWeekly
        return m
    }
}
