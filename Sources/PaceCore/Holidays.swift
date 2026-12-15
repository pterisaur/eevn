import Foundation

/// One all-day event from an iCalendar (ICS) file, expanded to the dates it covers.
public struct ICSEvent: Equatable, Sendable {
    public var summary: String
    /// Every date this event covers in the window (YYYY-MM-DD), recurrences included.
    public var days: [String]
}

/// What the parser did with a file: which events it used and which it had to skip.
public struct ICSParse: Equatable, Sendable {
    public var events: [ICSEvent]
    /// Recurring events whose rule uses parts this parser does not expand (for example
    /// "the 4th Thursday"). Only their first date is kept.
    public var unsupportedRules: Int
    /// Events with a time of day (not all-day). They never count as days off.
    public var timedEvents: Int
}

/// All-day events from an .ics file (RFC 5545), as the days they cover (DTEND is exclusive).
///
/// Supported: all-day DTSTART/DTEND (single and multi-day), folded lines, escaped text,
/// STATUS:CANCELLED, EXDATE, RECURRENCE-ID overrides, and RRULE with FREQ (DAILY, WEEKLY,
/// MONTHLY, YEARLY), INTERVAL, COUNT, UNTIL and, for WEEKLY, BYDAY without numbers.
/// BYMONTH and BYMONTHDAY are accepted when they repeat the start date. Any other rule
/// part (BYDAY with an ordinal like 4TH, BYSETPOS, BYYEARDAY, BYWEEKNO) is not expanded:
/// the event keeps its first date and is counted in `unsupportedRules`.
public enum ICSImport {
    public static func days(from text: String, matching filter: String? = nil) -> Set<String> {
        var out = Set<String>()
        for e in parse(text).events {
            if let f = filter, !f.isEmpty, !e.summary.localizedCaseInsensitiveContains(f) { continue }
            out.formUnion(e.days)
        }
        return out
    }

    /// Parses every all-day event; recurrences are expanded between `from` and `through`
    /// (inclusive, YYYY-MM-DD). The default window is two years back to three years ahead.
    public static func parse(_ text: String, from: String? = nil, through: String? = nil) -> ICSParse {
        let now = Date()
        let lo = from ?? WorkCalendar.iso(WorkCalendar.utc.date(byAdding: .year, value: -2, to: now)!)
        let hi = through ?? WorkCalendar.iso(WorkCalendar.utc.date(byAdding: .year, value: 3, to: now)!)
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")

        struct Raw {
            var uid = "", summary = ""
            var start: String?, end: String?, rule: String?, recurrenceID: String?
            var exdates: Set<String> = []
            var canceled = false, timed = false
        }
        var raws: [Raw] = []
        for block in unfolded.components(separatedBy: "BEGIN:VEVENT").dropFirst() {
            let body = block.components(separatedBy: "END:VEVENT").first ?? ""
            var r = Raw()
            for line in body.split(separator: "\n") {
                let l = String(line)
                guard let colon = l.firstIndex(of: ":") else { continue }
                let head = String(l[..<colon]).uppercased()
                let value = String(l[l.index(after: colon)...])
                let name = head.split(separator: ";").first.map(String.init) ?? head
                switch name {
                case "UID": r.uid = value
                case "SUMMARY": r.summary = unescape(value)
                case "DTSTART":
                    if let d = dateValue(head, value) { r.start = d } else { r.timed = true }
                case "DTEND": r.end = dateValue(head, value)
                case "RRULE": r.rule = value
                case "EXDATE":
                    for v in value.split(separator: ",") { if let d = dateOnly(String(v)) { r.exdates.insert(d) } }
                case "RECURRENCE-ID": r.recurrenceID = dateOnly(value)
                case "STATUS": r.canceled = value.uppercased() == "CANCELLED"
                default: break
                }
            }
            raws.append(r)
        }

        // A RECURRENCE-ID event replaces one occurrence of the series with the same UID.
        var replaced: [String: Set<String>] = [:]
        for r in raws where r.recurrenceID != nil && !r.uid.isEmpty { replaced[r.uid, default: []].insert(r.recurrenceID!) }

        var events: [ICSEvent] = []
        var unsupported = 0
        var timed = 0
        for r in raws {
            if r.timed { timed += 1; continue }
            guard let start = r.start, !r.canceled, let s = WorkCalendar.parseISO(start) else { continue }
            let length = max(1, r.end.flatMap(WorkCalendar.parseISO).map {
                WorkCalendar.utc.dateComponents([.day], from: s, to: $0).day ?? 1 } ?? 1)
            var starts: [String] = [start]
            if let rule = r.rule, r.recurrenceID == nil {
                if let expanded = expand(rule: rule, start: start, through: hi) {
                    starts = expanded
                } else {
                    unsupported += 1
                }
            }
            let skip = r.exdates.union(r.recurrenceID == nil ? (replaced[r.uid] ?? []) : [])
            var days: [String] = []
            for st in starts where !skip.contains(st) {
                guard let d0 = WorkCalendar.parseISO(st) else { continue }
                for i in 0..<min(length, 366) {
                    let iso = WorkCalendar.iso(WorkCalendar.utc.date(byAdding: .day, value: i, to: d0)!)
                    if iso >= lo && iso <= hi { days.append(iso) }
                }
            }
            if !days.isEmpty { events.append(ICSEvent(summary: r.summary, days: days)) }
        }
        return ICSParse(events: events, unsupportedRules: unsupported, timedEvents: timed)
    }

    /// Occurrence start dates of an RRULE, or nil when the rule uses unsupported parts.
    static func expand(rule: String, start: String, through: String) -> [String]? {
        var parts: [String: String] = [:]
        for p in rule.split(separator: ";") {
            let kv = p.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { parts[kv[0].uppercased()] = String(kv[1]).uppercased() }
        }
        guard let s = WorkCalendar.parseISO(start), let freq = parts["FREQ"] else { return nil }
        let cal = WorkCalendar.utc
        let c = cal.dateComponents([.year, .month, .day, .weekday], from: s)
        let allowed: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYDAY", "BYMONTH", "BYMONTHDAY", "WKST"]
        guard Set(parts.keys).isSubset(of: allowed) else { return nil }
        if let m = parts["BYMONTH"], m != String(c.month!) { return nil }
        if let d = parts["BYMONTHDAY"], d != String(c.day!) { return nil }
        let interval = max(1, Int(parts["INTERVAL"] ?? "1") ?? 1)
        let count = parts["COUNT"].flatMap { Int($0) }
        let until = parts["UNTIL"].flatMap { dateOnly($0) }
        let last = min(until ?? through, through)

        let codes = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        var weekdays: [Int]? = nil
        if let by = parts["BYDAY"] {
            guard freq == "WEEKLY" else { return nil }
            var w: [Int] = []
            for code in by.split(separator: ",") {
                guard let n = codes[String(code)] else { return nil }   // ordinals like 4TH
                w.append(n)
            }
            weekdays = w.sorted()
        }

        var out: [String] = []
        var seen = 0
        func emit(_ d: Date) -> Bool {
            let iso = WorkCalendar.iso(d)
            if iso > last { return false }
            if let count, seen >= count { return false }
            seen += 1
            out.append(iso)
            return out.count < 2000
        }
        switch freq {
        case "DAILY", "MONTHLY", "YEARLY":
            let comp: Calendar.Component = freq == "DAILY" ? .day : freq == "MONTHLY" ? .month : .year
            var i = 0
            while i < 5000 {
                guard let d = cal.date(byAdding: comp, value: i * interval, to: s) else { break }
                i += 1
                // A month without the start's day (the 31st, Feb 29) has no occurrence.
                if comp != .day, cal.component(.day, from: d) != c.day! { continue }
                if !emit(d) { break }
            }
        case "WEEKLY":
            let days = weekdays ?? [c.weekday!]
            let weekStart = cal.date(byAdding: .day, value: -(c.weekday! - 1), to: s)!
            var week = 0
            outer: while week < 5000 {
                let ws = cal.date(byAdding: .day, value: week * 7 * interval, to: weekStart)!
                for wd in days {
                    let d = cal.date(byAdding: .day, value: wd - 1, to: ws)!
                    if d < s { continue }
                    if !emit(d) { break outer }
                }
                week += 1
            }
        default:
            return nil
        }
        return out
    }

    /// An all-day value: VALUE=DATE, or a bare 8-digit date. Timed values return nil.
    static func dateValue(_ head: String, _ value: String) -> String? {
        if head.contains("VALUE=DATE-TIME") { return nil }
        let v = value.trimmingCharacters(in: .whitespaces)
        guard v.count == 8, v.allSatisfy(\.isNumber) else { return nil }
        return "\(v.prefix(4))-\(v.dropFirst(4).prefix(2))-\(v.suffix(2))"
    }

    /// The date part of a DATE or DATE-TIME value.
    static func dateOnly(_ value: String) -> String? {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard v.count >= 8, v.prefix(8).allSatisfy(\.isNumber) else { return nil }
        return "\(v.prefix(4))-\(v.dropFirst(4).prefix(2))-\(v.dropFirst(6).prefix(2))"
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    static func range(_ start: String, _ end: String?) -> [String] {
        guard let s = WorkCalendar.parseISO(start) else { return [] }
        let e = end.flatMap(WorkCalendar.parseISO) ?? WorkCalendar.utc.date(byAdding: .day, value: 1, to: s)!
        var out: [String] = []
        var d = s
        while d < e, out.count < 366 {
            let c = WorkCalendar.utc.dateComponents([.year, .month, .day], from: d)
            out.append(WorkCalendar.iso(c.year!, c.month!, c.day!))
            d = WorkCalendar.utc.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }
}
