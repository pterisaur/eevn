import Foundation

/// A manual re-pace: from `date` on, what is left of the cap is spread evenly over the
/// workdays left, today included, starting from what was spent before that day.
public struct Baseline: Codable, Equatable, Sendable {
    public var date: String
    public var spendBefore: Double
    public var resetsAt: Date
    public var setAt: Date
    /// Today's spend at the moment of the re-pace, so the pace mark starts at it.
    public var spentAtRepace: Double?
    /// How far through the workday the re-pace happened (0...1).
    public var fractionAtRepace: Double?

    public init(date: String, spendBefore: Double, resetsAt: Date, setAt: Date,
                spentAtRepace: Double? = nil, fractionAtRepace: Double? = nil) {
        self.date = date
        self.spendBefore = spendBefore
        self.resetsAt = resetsAt
        self.setAt = setAt
        self.spentAtRepace = spentAtRepace
        self.fractionAtRepace = fractionAtRepace
    }
}

public enum PaceState: String, Codable, Sendable, CaseIterable {
    case behind, onPace, ahead, farAhead
}

/// Why the plan share is what it is.
public enum PlanMode: String, Codable, Sendable {
    /// The month's even share: cap divided by its workdays.
    case even
    /// A manual re-pace (Re-pace button, `eevn repace`).
    case repaced
    /// Auto re-pace at the end of the previous workday.
    case autoEndOfDay
    /// Auto re-pace as soon as today's spend passed today's allowance.
    case autoWentOver
    /// Auto re-pace was turned on today: it re-paced once, at that moment.
    case autoTurnedOn
}

/// What a plan's amounts are: dollars of a monthly cap, or percent of a weekly limit.
public enum PlanUnit: String, Codable, Sendable { case dollars, percent }

public struct PlanInputs: Sendable {
    public var cap: Double
    /// The cycle's workdays (YYYY-MM-DD).
    public var workdays: [String]
    /// Today's local date.
    public var today: String
    /// How far through today's work hours it is, 0...1 (ignored on a day off).
    public var dayFraction: Double
    public var spendBeforeToday: Double
    public var spendNow: Double
    public var baseline: Baseline?
    public var autoRepace: Bool
    /// Workdays that count as half of one (0.5 in every sum of workdays).
    public var halfDays: Set<String>
    /// Each workday's share of a full one, when the cycle starts or ends inside a workday (weekly
    /// limits). Nil: 1, or 0.5 for a half day.
    public var weights: [String: Double]? = nil
    public var unit: PlanUnit = .dollars

    public init(cap: Double, workdays: [String], today: String, dayFraction: Double,
                spendBeforeToday: Double, spendNow: Double, baseline: Baseline? = nil, autoRepace: Bool = false,
                halfDays: Set<String> = []) {
        self.cap = cap
        self.workdays = workdays
        self.today = today
        self.dayFraction = dayFraction
        self.spendBeforeToday = spendBeforeToday
        self.spendNow = spendNow
        self.baseline = baseline
        self.autoRepace = autoRepace
        self.halfDays = halfDays
    }

    /// 1 for a workday, 0.5 for a half day, less for a day the cycle only partly covers.
    public func weight(_ d: String) -> Double { weights?[d] ?? (halfDays.contains(d) ? 0.5 : 1) }
}

/// Everything the popover, the chat line and the CLI show, from one rule set.
public struct PlanResult: Codable, Equatable, Sendable {
    public var today: String
    public var cap: Double
    /// cap / the month's workdays. Sets the height scale; never changes within a month.
    public var originalShare: Double
    /// The current plan share for every remaining workday. Not the chart's even-share line,
    /// which is drawn at `originalShare` and never moves with a re-pace.
    public var share: Double
    public var mode: PlanMode
    public var isWorkday: Bool
    /// 1-based position of today among the month's workdays (nil on a day off).
    public var workdayIndex: Int?
    public var workdaysTotal: Int
    /// Workdays after today.
    public var futureWorkdays: [String]
    /// Workdays before today, in this cycle.
    public var pastWorkdays: [String]
    /// What the plan expected to be spent by the start of today.
    public var planThroughYesterday: Double
    /// Unspent plan from past days moved onto today (manual mode, behind only).
    public var carryover: Double
    /// Today's plan share (without carryover); nil on a day off.
    public var todayShare: Double?
    /// Today's allowance: today's share plus carryover; nil on a day off.
    public var allowance: Double?
    public var spentToday: Double
    public var spendNow: Double
    public var spendBeforeToday: Double
    /// Where pace says today's spend should be by now, measured against the share only.
    public var paceMarkDollars: Double?
    /// True on the day of a manual re-pace: the mark started at the spend of that moment.
    public var repacedToday: Bool
    /// Signed overspend against the plan in dollars: positive = ahead, negative = behind.
    /// Auto mode: today's spend against today's pace mark.
    public var overDollars: Double
    /// overDollars / plan share.
    public var workdaysDelta: Double
    public var state: PaceState
    /// Each future workday's budget, in order, after the end-of-month shrink.
    public var futureBudgets: [Double]
    /// The share future days get (auto mode after going over: less than today's).
    public var futureShare: Double
    public var capLeft: Double
    public var capUsedUp: Bool
    /// True before the month's first workday (new month started, nothing to pace yet).
    public var beforeFirstWorkday: Bool
    public var dayFraction: Double
    public var autoRepace: Bool
    /// The cycle's half days (nil in a status written before half days existed).
    public var halfDays: [String]?
    /// Each workday's share of a full one (weekly limits; nil on a monthly cap).
    public var weights: [String: Double]? = nil
    /// Nil means dollars (a status written before weekly limits existed).
    public var unit: PlanUnit? = nil
    /// Weekly: a full day's share of the whole week, before any early reset. Sets the chart scale.
    public var weekShare: Double? = nil
    /// Weekly: when the limit was reset before its time, with how it is said ("today at 10 AM").
    public var earlyReset: String? = nil
    /// Weekly: the last date the week touches.
    public var cycleEnd: String? = nil
    /// Weekly: today is the day the week began.
    public var firstDay: Bool? = nil

    /// A weekly limit, paced in percent.
    public var isWeekly: Bool { unit == .percent }

    /// 1 for a workday, 0.5 for a half day, less for a day the cycle only partly covers.
    public func weight(_ d: String) -> Double { weights?[d] ?? ((halfDays ?? []).contains(d) ? 0.5 : 1) }

    /// Today's weight: 1, 0.5 on a half day, 0 on a day off.
    public var todayWeight: Double { isWorkday ? weight(today) : 0 }

    /// The cycle's workdays with half days counted as 0.5.
    public var workdaysWeight: Double {
        (pastWorkdays + futureWorkdays).reduce(todayWeight) { $0 + weight($1) }
    }

    /// Workdays left: future workdays plus today's unspent part of the workday.
    public var workdaysLeft: Double {
        futureWorkdays.reduce(0) { $0 + weight($1) } + todayWeight * (1 - dayFraction)
    }

    /// Today's spend is past today's allowance (spending eats into future days).
    public var overToday: Bool { allowance.map { spentToday > $0 + 1e-9 } ?? false }
}

public enum Plan {
    /// Ahead turns into far ahead past this share of the monthly cap.
    public static let farAheadCapShare = 0.20
    /// Behind / on pace / ahead boundaries, in workdays.
    public static let onPaceWorkdays = 0.5
    /// The Today row in tenths (0...10): cells filled by today's spend and where the pace mark
    /// sits, from the displayed (rounded) amounts. The chat row, the terminal row and the auto
    /// re-pace state all read it, so the pace words always match the picture: on pace means the
    /// fill and the mark land on the same cell (both round to the same tenth of today's
    /// allowance). The mark is the same one the panel and widget draw.
    public static func todayTenths(_ r: PlanResult) -> (filled: Int, pin: Int)? {
        guard let t = Rounded.today(r) else { return nil }
        func round10(_ x: Double) -> Int { Int((x * 10).rounded(.toNearestOrEven)) }
        let filled = t.allowance > 0 ? min(10, round10(Double(t.spent) / Double(t.allowance))) : 10
        // Auto re-pace: the pace mark against today's allowance (they differ from the clock
        // on the day auto re-pace was turned on). A manual plan keeps the clock, as before.
        let a = r.allowance ?? 0
        let markShare = r.autoRepace && a > 0 ? (r.paceMarkDollars ?? 0) / a : r.dayFraction
        return (max(0, filled), round10(min(1, max(0, markShare))))
    }

    public static func compute(_ i: PlanInputs) -> PlanResult {
        let days = i.workdays.sorted()
        let total = days.count
        func sum(_ ds: [String]) -> Double { ds.reduce(0) { $0 + i.weight($1) } }
        let weightTotal = sum(days)
        let original = weightTotal > 0 ? i.cap / weightTotal : 0
        let isWorkday = days.contains(i.today)
        let past = days.filter { $0 < i.today }
        let future = days.filter { $0 > i.today }
        let frac = isWorkday ? max(0, min(1, i.dayFraction)) : 0
        let spentToday = max(0, i.spendNow - i.spendBeforeToday)
        let capUsedUp = i.cap > 0 && i.spendNow >= i.cap - 0.005

        var r = PlanResult(
            today: i.today, cap: i.cap, originalShare: original, share: original, mode: .even, isWorkday: isWorkday,
            workdayIndex: isWorkday ? past.count + 1 : nil, workdaysTotal: total, futureWorkdays: future,
            pastWorkdays: past, planThroughYesterday: 0, carryover: 0, todayShare: nil, allowance: nil,
            spentToday: spentToday, spendNow: i.spendNow, spendBeforeToday: i.spendBeforeToday,
            paceMarkDollars: nil, repacedToday: false, overDollars: 0, workdaysDelta: 0, state: .onPace,
            futureBudgets: [], futureShare: original, capLeft: i.cap - i.spendNow, capUsedUp: capUsedUp,
            beforeFirstWorkday: past.isEmpty && !isWorkday && !future.isEmpty, dayFraction: frac,
            autoRepace: i.autoRepace, halfDays: days.filter { i.halfDays.contains($0) })
        r.weights = i.weights
        if i.unit == .percent { r.unit = .percent }
        let todayWeight = isWorkday ? i.weight(i.today) : 0

        if i.autoRepace { return auto(i, r) }

        // Manual plan: the even share, or a re-pace from its day on.
        var share = original
        var planY = original * sum(past)
        if let b = i.baseline, b.date <= i.today, days.contains(where: { $0 >= b.date }) {
            let from = days.filter { $0 >= b.date }
            share = max(0, i.cap - b.spendBefore) / sum(from)
            planY = b.spendBefore + share * sum(from.filter { $0 < i.today })
            r.mode = .repaced
            r.repacedToday = b.date == i.today && isWorkday
        }
        r.share = share
        r.futureShare = share
        r.planThroughYesterday = planY

        // a > 0: spent more than planned before today; a < 0: the unspent part carries over.
        let a = i.spendBeforeToday - planY
        let carry = isWorkday ? max(0, -a) : 0
        r.carryover = carry
        if isWorkday {
            // A half day gets half the share; its pace mark fills by the midpoint of work hours.
            let todayShare = share * todayWeight
            r.todayShare = todayShare
            r.allowance = todayShare + carry
            var mark = todayShare * frac
            if r.repacedToday, let s0 = i.baseline?.spentAtRepace, let f0 = i.baseline?.fractionAtRepace, f0 < 1 {
                let t = max(0, min(1, (frac - f0) / (1 - f0)))
                mark = s0 + (todayShare - s0) * t
            }
            r.paceMarkDollars = mark
        }
        let over = max(0, spentToday - (r.allowance ?? .infinity))
        let delta = isWorkday ? (over > 0 ? max(0, a) + over : a) : i.spendNow - planY
        r.overDollars = delta
        r.workdaysDelta = share > 0 ? delta / share : 0

        // Pace state: spend now against where the plan expects it by now.
        let diff = i.spendNow - (planY + (r.paceMarkDollars ?? 0))
        r.state = state(diffDollars: diff, share: share, cap: i.cap)

        // End of month: overspend comes off the end, right to left.
        var budgets = future.map { share * i.weight($0) }
        var overspend = max(0, delta)
        var k = budgets.count - 1
        while overspend > 1e-6, k >= 0 {
            let take = min(budgets[k], overspend)
            budgets[k] -= take
            overspend -= take
            k -= 1
        }
        r.futureBudgets = budgets
        return r
    }

    /// The one pace-state rule: diff is spend minus what pace expects by now.
    public static func state(diffDollars diff: Double, share: Double, cap: Double) -> PaceState {
        guard share > 0 else { return .onPace }
        let w = diff / share
        if w < -onPaceWorkdays { return .behind }
        if w <= onPaceWorkdays { return .onPace }
        return diff > farAheadCapShare * cap ? .farAhead : .ahead
    }

    /// Auto re-pace, stateless: today's allowance is what a 5 PM re-pace at the end of the
    /// last workday set; once today goes over, today closes at its spend and the rest of
    /// the cap spreads over the workdays after today.
    static func auto(_ i: PlanInputs, _ base: PlanResult) -> PlanResult {
        var r = base
        let first = base.pastWorkdays.isEmpty
        let futureWeight = base.futureWorkdays.reduce(0) { $0 + i.weight($1) }
        let todayWeight = base.todayWeight
        let left = futureWeight + todayWeight
        // Per full workday; a half day's allowance is half of it.
        let perDay = left > 0 ? max(0, i.cap - i.spendBeforeToday) / left : 0
        let todayAllowance = perDay * todayWeight
        func spread(_ dollars: Double) -> Double { futureWeight > 0 ? max(0, dollars) / futureWeight : 0 }
        r.planThroughYesterday = i.spendBeforeToday
        r.carryover = 0
        r.mode = first ? .even : .autoEndOfDay
        if r.isWorkday {
            r.todayShare = todayAllowance
            r.allowance = todayAllowance
            r.paceMarkDollars = todayAllowance * r.dayFraction
            // Turned on today: it re-paced once at that moment, so the pace mark runs from
            // the spend then to today's allowance at the end of the workday.
            if let b = i.baseline, b.date == i.today, let s0 = b.spentAtRepace, let f0 = b.fractionAtRepace, f0 < 1 {
                let f = max(0, min(1, (r.dayFraction - f0) / (1 - f0)))
                r.paceMarkDollars = s0 + (todayAllowance - s0) * f
                r.mode = .autoTurnedOn
            }
            if r.spentToday > todayAllowance + 1e-9 {
                r.mode = .autoWentOver
                r.futureShare = spread(i.cap - i.spendNow)
                r.share = r.futureShare
                r.state = .farAhead
                r.overDollars = r.spentToday - todayAllowance
            } else {
                r.share = perDay
                r.futureShare = perDay
                // End of the workday (5 PM, or the first refresh after it): what is left
                // spreads over the workdays after today.
                if r.dayFraction >= 1, !r.futureWorkdays.isEmpty {
                    r.futureShare = spread(i.cap - i.spendNow); r.share = r.futureShare
                }
                if r.dayFraction >= 1, r.mode == .autoTurnedOn { r.mode = .autoEndOfDay }
                let diff = r.spentToday - (r.paceMarkDollars ?? 0)
                // The words follow the Today row: ahead when the fill runs past the pace mark,
                // behind when it stops short of it, on pace when both land on the same tenth.
                if let c = todayTenths(r), Rounded.today(r)?.allowance ?? 0 > 0 {
                    r.state = c.filled > c.pin ? .ahead : (c.filled < c.pin ? .behind : .onPace)
                } else {
                    r.state = .onPace
                }
                r.overDollars = diff
            }
        } else {
            let share = spread(i.cap - i.spendNow)
            r.share = share
            r.futureShare = share
            r.state = .onPace
            r.overDollars = 0
        }
        r.workdaysDelta = r.share > 0 ? r.overDollars / r.share : 0
        r.futureBudgets = r.futureWorkdays.map { r.futureShare * i.weight($0) }
        return r
    }

    /// The baseline a re-pace taken now saves.
    public static func repace(_ i: PlanInputs, resetsAt: Date, at: Date) -> Baseline {
        Baseline(date: i.today, spendBefore: i.spendBeforeToday, resetsAt: resetsAt, setAt: at,
                 spentAtRepace: max(0, i.spendNow - i.spendBeforeToday), fractionAtRepace: i.dayFraction)
    }
}

/// Displayed amounts add up as displayed: round each total first, then derive.
public enum Rounded {
    /// Whole dollars, half away from zero.
    public static func whole(_ d: Double) -> Int { Int((d + (d >= 0 ? 1e-9 : -1e-9)).rounded(.toNearestOrAwayFromZero)) }

    public struct Today: Equatable, Sendable {
        public var share: Int
        public var carry: Int
        public var spent: Int
        public var allowance: Int { share + carry }
        /// allowance - spent (negative when over).
        public var left: Int { allowance - spent }
    }

    public static func today(_ r: PlanResult) -> Today? {
        guard let s = r.todayShare else { return nil }
        return Today(share: whole(s), carry: whole(r.carryover), spent: whole(r.spentToday))
    }

    /// One decimal, as the pace words show it ("1.0", "5.6").
    public static func workdays(_ w: Double) -> String { String(format: "%.1f", (abs(w) * 10).rounded() / 10) }

    /// "10.5", "19": workdays left, one decimal unless whole.
    public static func workdaysLeft(_ w: Double) -> String {
        let t = (w * 10).rounded() / 10
        return t == t.rounded() ? String(Int(t)) : String(format: "%.1f", t)
    }

    /// The re-pace delta as displayed: rounded new minus rounded old.
    public static func delta(old: Double, new: Double) -> Int { whole(new) - whole(old) }
}

/// Heights of the daily chart: one stable dollar scale per month.
public enum Heights {
    /// The popover chart's full height in points.
    public static let top = 52.0
    public static let minimum = 2.0
    public static let emptyFuture = 1.0
    /// The scale top is at least this many even shares, so the even-share line sits at half
    /// the chart height (26 pt) until a taller bar pushes it lower.
    public static let shareMultiple = 2.0

    /// Dollars that reach the chart top: the largest of 2x the month's original even share,
    /// the tallest past day, and today's full column (its allowance with any carryover, or its
    /// spend when that is higher). The tallest bar above 2x the share reaches the top and nothing
    /// is clipped. Future days never set it, and a re-pace changes it only through today's column.
    public static func scale(originalShare: Double, pastSpends: [Double], today: Double = 0) -> Double {
        max(shareMultiple * originalShare, pastSpends.max() ?? 0, today, 0.01)
    }

    /// A spent day's height in points (unclipped above the top; the chart clips).
    public static func height(_ dollars: Double, scale: Double) -> Double {
        max(minimum, dollars / scale * top)
    }

    /// The fixed scale bar colors are read on: 2.5 even shares at 48 pt, so the even-share line
    /// is 19.2 pt there. It depends on the month's original even share alone; the drawn scale
    /// (above) never recolors a bar, and a bar's color depends only on dollars / even share.
    public static let colorTop = 48.0
    public static let colorMultiple = 2.5

    public static func colorHeight(_ dollars: Double, originalShare: Double) -> Double {
        max(minimum, dollars / max(colorMultiple * originalShare, 0.01) * colorTop)
    }

    /// The even-share line on that fixed color scale (19.2 pt).
    public static let colorLine = colorTop / colorMultiple

    /// A future day's height: its budget on the same scale; an empty day is a 1 pt line.
    public static func futureHeight(_ dollars: Double, scale: Double) -> Double {
        dollars <= 0.005 ? emptyFuture : max(minimum, dollars / scale * top)
    }
}
