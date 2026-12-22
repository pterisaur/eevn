import Foundation
import PaceCore

/// The rest of the month after today, for the Details chart: every calendar day through the
/// month's last day, with each future workday's budget (shown as an unspent bar, as in the
/// popover) and the other days marked as days off.
public struct FutureDay: Equatable, Sendable, Identifiable {
    public var id: String { date }
    public var date: String
    public var budget: Double
    public var isWorkday: Bool
}

public enum MonthRest {
    public static func days(plan p: PlanResult) -> [FutureDay] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter()
        f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let today = f.date(from: p.today) else { return [] }
        let month = cal.component(.month, from: today)
        var budgets: [String: Double] = [:]
        for (i, d) in p.futureWorkdays.enumerated() where i < p.futureBudgets.count { budgets[d] = p.futureBudgets[i] }
        var out: [FutureDay] = []
        var day = cal.date(byAdding: .day, value: 1, to: today)!
        // A month runs to its last day; a week to the day it resets.
        while true {
            let s = f.string(from: day)
            guard p.cycleEnd.map({ s <= $0 }) ?? (cal.component(.month, from: day) == month) else { break }
            out.append(FutureDay(date: s, budget: budgets[s] ?? 0, isWorkday: budgets[s] != nil))
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return out
    }
}
