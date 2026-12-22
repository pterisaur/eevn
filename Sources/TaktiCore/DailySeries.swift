import Foundation
import PaceCore

/// One day of the cycle for the chart: what was spent, what the allowance was that
/// morning, and whether the spend is measured from cap readings or estimated.
public struct DayPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: String { date }
    public var date: String
    public var dollars: Double
    public var allowance: Double?
    public var isWorkday: Bool
    /// True when cap readings did not bracket the day and the local Claude Code scan was used.
    public var estimated: Bool
    public var isToday: Bool
    /// No cap reading and no local log entry for the day.
    public var noReading: Bool = false
    /// Weekly: the limit was reset after this day, so it no longer counts.
    public var beforeReset: Bool? = nil
    /// Weekly: the day's share of a full day.
    public var weight: Double? = nil
}

public enum DailySeries {
    public static func build(reading r: Reading, history: [HistoryEntry], local: LocalReport?,
                             calendar cal: WorkCalendar, now: Date) -> [DayPoint] {
        if r.isWeekly { return WeeklyUse.build(reading: r, history: history, calendar: cal, now: now).days }
        let history = history.filter { $0.plan != .weekly }
        let resets = r.cycleResetsAt
        let start = cal.cycleStart(resetsAt: resets)
        let today = cal.clock(now).date
        let dates = WorkCalendar.dates(from: cal.cycleFirstDate(resetsAt: resets), through: today)
        let inCycle = history.filter { $0.t >= start && $0.t <= now }.sorted { $0.t < $1.t }

        // Known points of the cap's spend. The cap resets to $0 at the cycle start, so when a
        // reading from the previous cycle exists (Eevn was running then), the reset itself is
        // a known point; readings are never differenced across a reset.
        var pts: [(t: Date, used: Double)] = inCycle.map { ($0.t, $0.used) }
        if history.contains(where: { $0.t < start }) { pts.insert((start, 0), at: 0) }

        // Each date's span; the first date also takes the evening before it that is already in
        // the cycle, and today ends now.
        let spans: [(iso: String, s: Date, e: Date, full: TimeInterval)] = dates.compactMap { iso in
            guard let s = cal.dayStart(iso) else { return nil }
            let next = cal.local.date(byAdding: .day, value: 1, to: s)!
            let s0 = iso == dates.first ? min(s, start) : s
            return (iso, s0, min(next, now), next.timeIntervalSince(s0))
        }

        // Spread each gap between two readings over the dates it covers: by the logged spend
        // in each date's part of the gap when every date in it has logs, otherwise by time.
        var measuredDollars: [String: Double] = [:]
        if pts.count >= 2 {
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                guard b.t > a.t else { continue }
                let delta = max(0, b.used - a.used)
                var parts: [(iso: String, logW: Double?, time: Double)] = []
                for sp in spans {
                    let o = min(sp.e, b.t).timeIntervalSince(max(sp.s, a.t))
                    guard o > 0 else { continue }
                    parts.append((sp.iso, local?.dollars(on: sp.iso).map { $0 * o / sp.full }, o))
                }
                let byLogs = !parts.isEmpty && parts.allSatisfy { $0.logW != nil } && parts.reduce(0) { $0 + $1.logW! } > 0
                let total = byLogs ? parts.reduce(0) { $0 + $1.logW! } : parts.reduce(0) { $0 + $1.time }
                guard total > 0 else { continue }
                for x in parts { measuredDollars[x.iso, default: 0] += delta * (byLogs ? x.logW! : x.time) / total }
            }
        }

        // A date is measured when readings bracket it: one at or before its start and one at
        // or after its end (today: any reading since it began). Otherwise it is estimated from
        // Claude Code's logs on this Mac.
        var spends: [(date: String, dollars: Double, estimated: Bool, none: Bool)] = []
        for sp in spans {
            let isToday = sp.iso == today
            let before = pts.first.map { $0.t <= sp.s } ?? false
            let after = pts.last.map { isToday ? $0.t > sp.s : $0.t >= sp.e } ?? false
            if before, after {
                spends.append((sp.iso, measuredDollars[sp.iso] ?? 0, false, false))
            } else {
                let l = local?.dollars(on: sp.iso)
                spends.append((sp.iso, l ?? 0, true, l == nil))
            }
        }

        // Spend before each day, counted back from the current reading so the series ends on the cap total.
        var befores: [String: Double] = [:]
        var running = r.usedDollars
        for d in spends.reversed() {
            running -= d.dollars
            befores[d.date] = max(0, running)
        }
        let workdays = cal.cycleWorkdays(resetsAt: resets) ?? []
        return spends.map { d in
            let work = workdays.contains(d.date)
            let left = workdays.filter { $0 >= d.date }.reduce(0) { $0 + cal.weight($1) }
            let allowance = work && left > 0 ? (r.limitDollars - (befores[d.date] ?? 0)) / left * cal.weight(d.date) : nil
            return DayPoint(date: d.date, dollars: d.dollars, allowance: allowance, isWorkday: work,
                            estimated: d.estimated, isToday: d.date == today, noReading: d.none && d.date != today)
        }
    }
}
