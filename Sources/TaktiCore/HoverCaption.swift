import Foundation
import PaceCore

/// The text a chart's caption line shows while a bar is hovered (one fixed
/// place above the chart, updated per bar, back to the default text when the hover ends).
/// The popover uses each `ChartDay.tooltip`; the Details chart uses `details`.
public enum HoverCaption {
    /// The caption line's width in the popover; every caption must fit it on one line.
    public static let popoverWidth = 308.0
    public static let popoverFontSize = 12.0

    /// One day of the Details chart: date, then day off or half day, then the spend with
    /// "(est.)" when estimated, then any carryover on today.
    public static func details(_ p: DayPoint, plan: PlanResult?) -> String {
        var parts = [p.isToday ? "Today, \(Fmt.day(p.date))" : Fmt.day(p.date)]
        if !p.isWorkday { parts.append("day off") }
        else if let plan, (plan.halfDays ?? []).contains(p.date) { parts.append("half day") }
        if p.noReading { parts.append("no reading") }
        else if let plan, plan.isWeekly {
            parts.append("\(Words.ofWeek(p.dollars)) used\(p.beforeReset == true ? " before the reset" : "")\(p.estimated ? " (est.)" : "")")
        } else {
            let share = plan.map { $0.cap > 0 && p.dollars >= 0.005 ? " \u{2022} \(Int((p.dollars / $0.cap * 100).rounded()))% of cap" : "" } ?? ""
            parts.append("\(Money.full(p.dollars)) spent\(p.estimated ? " (est.)" : "")\(share)")
        }
        if p.isToday, let plan, plan.carryover > 0.005 {
            parts.append("\(plan.isWeekly ? Words.ofWeek(plan.carryover) : Money.whole(Rounded.whole(plan.carryover))) carried over")
        }
        return parts.joined(separator: " \u{2022} ")
    }
}

extension Status {
    /// Today's use as a share of today's budget, for the alerts.
    public var todayUsedPercent: Int? { plan.map(Words.todayUsed) }
}
