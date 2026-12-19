import Foundation
import PaceCore

/// What one date is, with one winner from every source of days off. Order: public holiday,
/// calendar event (a half day when every event that day says "half day"), the no-work-days
/// file, then what was added in Eevn. "Work this day anyway" overrides the winner.
/// Weekends have no winner: they are never days off.
public struct DayWinner: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case holiday, calendar, calendarHalf, file, added, addedHalf }
    public var kind: Kind
    /// The holiday name, the calendar entry ("title (calendar)"), or the label added in Eevn.
    public var label: String
    /// "Work this day anyway" is set: a full workday.
    public var worked: Bool
    /// Also added in Eevn, but a higher source wins, so the entry has no effect.
    public var shadowedAdded: Bool

    public var isHalf: Bool { !worked && (kind == .calendarHalf || kind == .addedHalf) }
    public var isOff: Bool { !worked && !isHalf }

    public static func resolve(_ iso: String, holidays: [String: String], calendar: [String: [String]],
                               calendarHalf: Set<String>, file: Set<String>, daysOff: DaysOff,
                               labels: [String: String], regularDaysOff: Set<Int> = WorkCalendar.weekend) -> DayWinner? {
        guard !WorkCalendar.isRegularDayOff(iso, regularDaysOff) else { return nil }
        let hasAdded = daysOff.added.contains(iso) || daysOff.half.contains(iso)
        let found: (Kind, String)?
        if let h = holidays[iso] {
            found = (.holiday, h)
        } else if let c = calendar[iso]?.first {
            found = (calendarHalf.contains(iso) ? .calendarHalf : .calendar, c)
        } else if file.contains(iso) {
            found = (.file, "Day off")
        } else if daysOff.added.contains(iso) {
            found = (.added, labels[iso] ?? "Day off")
        } else if daysOff.half.contains(iso) {
            found = (.addedHalf, labels[iso] ?? "Half day")
        } else {
            found = nil
        }
        guard let (kind, label) = found else { return nil }
        return DayWinner(kind: kind, label: label, worked: daysOff.removed.contains(iso),
                         shadowedAdded: hasAdded && kind != .added && kind != .addedHalf)
    }
}

extension Engine {
    /// The winner for each date, from the engine's own sources.
    public func dayWinner(_ iso: String, settings s: Settings) -> DayWinner? {
        DayWinner.resolve(iso, holidays: holidayDays(settings: s), calendar: calendarDaysOff(),
                          calendarHalf: calendarHalfDays(), file: s.importedDaysOff(),
                          daysOff: s.daysOff, labels: s.dayOffLabels, regularDaysOff: s.regularDaysOffSet)
    }
}

extension CalendarFeed {
    /// Days found on weekdays only: weekends are never days off.
    public var weekdaysFound: Int { weekdaysFound(regularDaysOff: WorkCalendar.weekend) }

    /// Days found outside the regular days off.
    public func weekdaysFound(regularDaysOff: Set<Int>) -> Int {
        days.keys.filter { !WorkCalendar.isRegularDayOff($0, regularDaysOff) }.count
    }
}
