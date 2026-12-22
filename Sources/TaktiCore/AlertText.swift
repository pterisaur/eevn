import Foundation
import PaceCore

/// The words of every notification Eevn posts, in one place, so the app's real alerts and
/// `eevn alerts test` say exactly the same thing.
public struct AlertText: Equatable, Sendable {
    public var title: String
    public var body: String

    /// The same alert on a weekly limit, in percent.
    static func name(_ weekly: Bool) -> String { weekly ? "Claude limit" : "Claude budget" }

    private static func percent(_ n: Int, _ of: Int) -> Int { of > 0 ? Int((Double(n) / Double(of) * 100).rounded()) : 0 }

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    /// Today went over its allowance (auto re-pace on: it re-paced at that moment).
    public static func over(spent: Int, allowance: Int, futureShare: Int, weekly: Bool = false, todayUsed: Int? = nil) -> AlertText {
        let m = Amount(percent: weekly)
        return AlertText(title: "\(name(weekly)): today went over",
                  body: weekly ? "Today is \(todayUsed ?? percent(spent, allowance))% used. Re-paced: \(futureShare)% of your week a day from tomorrow."
                      : "\(m.whole(spent)) of \(m.whole(allowance)). Re-paced: \(m.whole(futureShare)) a day from tomorrow.")
    }

    /// The daily allowance dropped below half the original plan (auto re-pace on).
    public static func low(share: Int, originalShare: Int, weekly: Bool = false) -> AlertText {
        let m = Amount(percent: weekly)
        return AlertText(title: "\(name(weekly)): daily allowance below half the plan",
                  body: "\(m.whole(share))\(weekly ? " of your week" : "") a day now; the plan was \(m.whole(originalShare)).")
    }

    /// A share of today's allowance used (the first and second alerts).
    public static func used(_ threshold: Double, spent: Int, left: Int, allowance: Int, weekly: Bool = false, todayUsed: Int? = nil) -> AlertText {
        let m = Amount(percent: weekly)
        if weekly {
            let used = todayUsed ?? percent(spent, allowance)
            if threshold >= 1 {
                return AlertText(title: "\(name(weekly)): today's allowance is used up",
                                 body: "Today is \(used)% used. More today comes off the end of the week.")
            }
            return AlertText(title: "\(name(weekly)): \(Int((threshold * 100).rounded()))% of today used",
                             body: "\(max(0, 100 - used))% of today left, \(max(0, left))% of your week.")
        }
        if threshold >= 1 {
            return AlertText(title: "\(name(weekly)): today's allowance is used up",
                             body: "Spent \(m.whole(spent)) of \(m.whole(allowance)). More today comes off the end of the month.")
        }
        return AlertText(title: "\(name(weekly)): \(Int((threshold * 100).rounded()))% of today used",
                         body: "\(m.whole(max(0, left))) left of \(m.whole(allowance)) today.")
    }

    /// Ahead of pace by this many workdays.
    public static func ahead(workdays: Double, weekly: Bool = false) -> AlertText {
        AlertText(title: "\(name(weekly)): \(Rounded.workdays(workdays)) \(weekly ? "days" : "workdays") ahead of pace",
                  body: "Ahead-of-pace alert. Re-pace to spread what's left over the remaining \(weekly ? "days" : "workdays").")
    }
}

/// `eevn alerts test [name]`: each alert as a real notification, with sample numbers from
/// the current reading, titled "(test)". Shown whatever the settings say, and never counted
/// against the once-a-day limit.
public enum AlertTest {
    public enum Kind: String, CaseIterable, Sendable {
        case over, low, first, second, ahead
    }

    public static let names = Kind.allCases.map(\.rawValue).joined(separator: ", ")

    /// No name: all five. A known name: that one. Anything else: nil.
    public static func parse(_ arg: String?) -> [Kind]? {
        guard let a = arg?.lowercased(), !a.isEmpty else { return Kind.allCases }
        return Kind(rawValue: a).map { [$0] }
    }

    /// The numbers a sample uses: today's from the reading, or fixed ones when there is none.
    public struct Numbers: Equatable, Sendable {
        public var spent: Int, allowance: Int, share: Int, originalShare: Int, futureShare: Int
        public var workdaysAhead: Double
        public var thresholds: [Double]
        public var weekly = false

        public static let fixture = Numbers(spent: 86, allowance: 131, share: 54, originalShare: 120,
                                            futureShare: 52, workdaysAhead: 2.5, thresholds: [0.8, 1.0])

        public init(spent: Int, allowance: Int, share: Int, originalShare: Int, futureShare: Int,
                    workdaysAhead: Double, thresholds: [Double]) {
            self.spent = spent; self.allowance = allowance; self.share = share
            self.originalShare = originalShare; self.futureShare = futureShare
            self.workdaysAhead = workdaysAhead; self.thresholds = thresholds
        }

        /// From a plan: today's spend and allowance, the shares, and the pace, each falling
        /// back to the fixture when the reading has no value for it.
        public init(plan p: PlanResult?, thresholds: [Double]) {
            var n = Numbers.fixture
            n.thresholds = thresholds.count >= 2 ? thresholds.sorted() : Numbers.fixture.thresholds
            if p?.isWeekly == true {
                n = Numbers(spent: 12, allowance: 14, share: 6, originalShare: 14, futureShare: 13, workdaysAhead: 1.5, thresholds: n.thresholds)
                n.weekly = true
            }
            if let p, let t = Rounded.today(p), t.allowance > 0 {
                n.spent = t.spent
                n.allowance = t.allowance
                n.share = Rounded.whole(p.share)
                n.originalShare = Rounded.whole(p.originalShare)
                n.futureShare = Rounded.whole(p.futureShare)
                if p.workdaysDelta > 0.05 { n.workdaysAhead = p.workdaysDelta }
            }
            self = n
        }
    }

    public static func text(_ k: Kind, _ n: Numbers) -> AlertText {
        var a: AlertText
        switch k {
        case .over:
            a = .over(spent: max(n.spent, n.allowance + 1), allowance: n.allowance, futureShare: n.futureShare, weekly: n.weekly)
        case .low:
            a = .low(share: min(n.share, n.originalShare / 2 - 1), originalShare: n.originalShare, weekly: n.weekly)
        case .first, .second:
            let th = k == .first ? n.thresholds.first! : n.thresholds.last!
            let spent = max(n.spent, Rounded.whole(Double(n.allowance) * th))
            a = .used(th, spent: spent, left: n.allowance - spent, allowance: n.allowance, weekly: n.weekly)
        case .ahead:
            a = .ahead(workdays: n.workdaysAhead, weekly: n.weekly)
        }
        a.title += " (test)"
        return a
    }

    /// Why the real alert would not show right now, or nil when it would (or already could).
    /// `fired` is what alerts.json records as shown today.
    public static func skipReason(_ k: Kind, status st: Status, settings: Settings, fired: [Double]) -> String? {
        guard let p = st.plan, let t = st.today else { return "no reading yet" }
        if st.stale { return "the reading is stale" }
        if !t.isWorkday { return p.isWeekly ? "a day off" : "not a workday" }
        let used = (t.allowanceUsedPercent ?? 0) / 100
        func pct(_ d: Double) -> String { "\(Int((d * 100).rounded()))%" }
        switch k {
        case .over, .low:
            if !p.autoRepace { return "auto re-pace is off (this alert is for auto re-pace; the first and second alerts apply)" }
            if k == .over {
                if fired.contains(1.0) { return "already shown today" }
                if p.mode != .autoWentOver { return "today has not gone over (\(pct(used)) of today's allowance used)" }
            } else {
                if !settings.lowAllowanceAlert { return "turned off in Settings" }
                if p.share >= p.originalShare / 2 { return "the allowance is not below half the plan" }
            }
        case .first, .second:
            if p.autoRepace { return "auto re-pace is on (it uses the over and low alerts instead)" }
            let th = settings.alertThresholds.count >= 2 ? settings.alertThresholds.sorted() : [0.8, 1.0]
            let x = k == .first ? th.first! : th.last!
            if fired.contains(x) { return "already shown today" }
            if used < x { return "below its threshold (\(pct(used)) of today's allowance used, alert at \(pct(x)))" }
        case .ahead:
            if p.autoRepace { return "auto re-pace is on (it re-paces instead)" }
            guard let w = settings.driftAlertWorkdays else { return "turned off in Settings" }
            if fired.contains(Engine.driftKey) { return "already shown today" }
            if p.workdaysDelta <= w { return "not that far ahead (\(Rounded.workdays(max(0, p.workdaysDelta))) of \(Rounded.workdays(w)) \(p.isWeekly ? "days" : "workdays"))" }
        }
        return nil
    }

    /// The app's reply to the command line: how many were posted, or why none were.
    public enum Reply: String, Sendable {
        case posted, denied, notDetermined
    }

    public static let request = Notification.Name("\(Brand.bundleID).alertsTest")
    public static let reply = Notification.Name("\(Brand.bundleID).alertsTestReply")
    public static let whereToAllow = "System Settings \u{203A} Notifications \u{203A} \(Brand.name)"
}
