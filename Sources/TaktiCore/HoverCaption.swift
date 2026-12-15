import Foundation
import PaceCore

/// The text a chart's caption line shows while a bar is hovered (CodexBar-style: one fixed
/// place above the chart, updated per bar, back to the default text when the hover ends).
/// The popover uses each `ChartDay.tooltip`; the Details chart uses `details`.
public enum HoverCaption {
    /// The caption line's width in the popover; every caption must fit it on one line.
    public static let popoverWidth = 308.0
    public static let popoverFontSize = 10.0

    /// One day of the Details chart: date, then day off or half day, then the spend with
    /// "(est.)" when estimated, then any carryover on today.
    public static func details(_ p: DayPoint, plan: PlanResult?) -> String {
        var parts = [p.isToday ? "Today, \(Fmt.day(p.date))" : Fmt.day(p.date)]
        if !p.isWorkday { parts.append("day off") }
        else if let plan, plan.weight(p.date) < 1 { parts.append("half day") }
        if p.noReading { parts.append("no reading") }
        else { parts.append("\(Money.full(p.dollars)) spent\(p.estimated ? " (est.)" : "")") }
        if p.isToday, let plan, plan.carryover > 0.005 {
            parts.append("\(Money.whole(Rounded.whole(plan.carryover))) carried over")
        }
        return parts.joined(separator: " \u{00B7} ")
    }
}
