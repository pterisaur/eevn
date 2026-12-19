import Foundation

/// Day-of-week names for the week settings, as Calendar weekdays (1 Sunday ... 7 Saturday).
public enum Weekdays {
    public static let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    public static let short = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// "Sunday" for 1.
    public static func name(_ d: Int) -> String { (1...7).contains(d) ? names[d - 1] : "?" }

    /// 1 for "sun", "Sunday" or "1"; nil for anything else.
    public static func parse(_ v: String) -> Int? {
        let t = v.trimmingCharacters(in: .whitespaces).lowercased()
        if let n = Int(t), (1...7).contains(n) { return n }
        guard t.count >= 2 else { return nil }
        return names.firstIndex { $0.lowercased().hasPrefix(t) }.map { $0 + 1 }
    }

    /// "sat,sun", "fri sat" or "none": sorted, unique days. Throws for an unknown day or all seven.
    public static func parseList(_ v: String) throws -> [Int] {
        let t = v.trimmingCharacters(in: .whitespaces).lowercased()
        if t == "none" || t.isEmpty { return [] }
        var out = Set<Int>()
        for part in t.split(whereSeparator: { $0 == "," || $0 == " " }) {
            guard let d = parse(String(part)) else { throw WeekdayError("\(part) isn't a day of the week. Use names, like sat,sun.") }
            out.insert(d)
        }
        guard out.count < 7 else { throw WeekdayError("At least one day each week has to be a workday.") }
        return out.sorted()
    }

    /// "Saturday and Sunday", "Friday", "none": Monday-first order, so the weekend reads as
    /// people say it.
    public static func list(_ days: [Int]) -> String {
        let n = Set(days).sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map(name)
        switch n.count {
        case 0: return "none"
        case 1: return n[0]
        default: return n.dropLast().joined(separator: ", ") + " and " + n.last!
        }
    }

    /// Blank cells before the 1st in a calendar whose columns start on `start`: the 1st's
    /// weekday counted from the week start (0 when the month starts on the week start).
    public static func lead(firstOfMonth: Int, weekStart start: Int) -> Int {
        (firstOfMonth - start + 7) % 7
    }

    /// The seven weekdays in order from `start`: [2, 3, 4, 5, 6, 7, 1] for a Monday start.
    public static func ordered(from start: Int) -> [Int] {
        let s = (1...7).contains(start) ? start : 1
        return (0..<7).map { (s - 1 + $0) % 7 + 1 }
    }
}

public struct WeekdayError: Error, LocalizedError, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
    public var errorDescription: String? { message }
}
