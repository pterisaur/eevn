import Foundation

/// Days off = days from the imported no-work-days file, plus days added by hand,
/// minus days put back by hand. Weekends are never workdays and need no entry.
///
/// One winner per date, in this order: public holiday, calendar event (a full day off,
/// or a half day when every event that day says "half day"), the no-work-days file, then
/// what was added by hand (a whole day or a half day). "Work this day anyway" (`removed`)
/// overrides all of them. Weekends are never days off.
///
/// Half days: a day in `half` is a workday that counts as half of one, ending at the
/// midpoint of work hours. Files written before half days existed have no "half" key and
/// read as none.
public struct DaysOff: Codable, Equatable, Sendable {
    public var added: Set<String>
    public var removed: Set<String>
    public var half: Set<String>

    public init(added: Set<String> = [], removed: Set<String> = [], half: Set<String> = []) {
        self.added = added
        self.removed = removed
        self.half = half
    }

    enum CodingKeys: String, CodingKey { case added, removed, half }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        added = try c.decodeIfPresent(Set<String>.self, forKey: .added) ?? []
        removed = try c.decodeIfPresent(Set<String>.self, forKey: .removed) ?? []
        half = try c.decodeIfPresent(Set<String>.self, forKey: .half) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(added, forKey: .added)
        try c.encode(removed, forKey: .removed)
        // Only written when used, so a file without half days looks as it always did.
        if !half.isEmpty { try c.encode(half, forKey: .half) }
    }

    /// Full days off and half days, one winner per date. `higher` is every full day off
    /// from public holidays and calendars, `file` the no-work-days file, `calendarHalf` the
    /// calendar half days. Regular days off (`regularDaysOff`, weekend by default) are dropped.
    public func resolve(higher: Set<String> = [], file: Set<String> = [], calendarHalf: Set<String> = [],
                        regularDaysOff: Set<Int> = WorkCalendar.weekend)
        -> (off: Set<String>, half: Set<String>) {
        let regular = WorkCalendar.validDaysOff(regularDaysOff)
        let halfDays = calendarHalf.subtracting(higher)
            .union(half.subtracting(higher).subtracting(calendarHalf).subtracting(file))
            .subtracting(removed)
            .filter { !WorkCalendar.isRegularDayOff($0, regular) }
        let off = higher.union(file).union(added)
            .subtracting(removed).subtracting(halfDays)
            .filter { !WorkCalendar.isRegularDayOff($0, regular) }
        return (off, halfDays)
    }

    /// Full days off from the file and by hand (no calendars).
    public func effective(imported: Set<String>) -> Set<String> { resolve(file: imported).off }

    /// The whole day off.
    public mutating func add(_ iso: String) {
        removed.remove(iso)
        half.remove(iso)
        added.insert(iso)
    }

    /// Deletes what was added by hand (a whole day or a half day). The date goes back to
    /// what its other sources say; a public holiday stays off until worked anyway.
    public mutating func remove(_ iso: String) {
        added.remove(iso)
        half.remove(iso)
    }

    /// "Work this day anyway": a full workday whatever any source says.
    public mutating func workAnyway(_ iso: String) {
        removed.insert(iso)
    }

    /// Off from the midpoint of work hours.
    public mutating func addHalf(_ iso: String) {
        added.remove(iso)
        half.insert(iso)
    }

    /// Drops a half day set by hand; the day goes back to what its other sources say.
    public mutating func clearHalf(_ iso: String) {
        half.remove(iso)
    }

    /// Reads `{"days": ["YYYY-MM-DD", ...]}`, the shape of data/work-calendar/no-work-days.json.
    public static func importFile(_ url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let days = obj["days"] as? [String] else { return [] }
        return Set(days.filter(isISODate))
    }

    public static func isISODate(_ s: String) -> Bool {
        let p = s.split(separator: "-")
        return p.count == 3 && p[0].count == 4 && p[1].count == 2 && p[2].count == 2
            && WorkCalendar.parseISO(s) != nil
    }
}
