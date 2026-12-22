import XCTest
@testable import PaceCore

/// The pace math against the spec's worked examples: December 2026, $1,250 cap,
/// 23 workdays, workday 13 at 12:30 PM (half the workday), 11 workdays left including today.
final class PlanTests: XCTestCase {
    static let dec: [String] = {
        let cal = WorkCalendar(daysOff: [])
        return cal.cycleWorkdays(resetsAt: iso("2027-01-01T00:00:00Z"))!
    }()
    let today = PlanTests.dec[12]  // workday 13: Thu Dec 17 2026
    let share = 1250.0 / 23

    func plan(before: Double, spent: Double, frac: Double = 0.5, baseline: Baseline? = nil, auto: Bool = false,
              today: String? = nil) -> PlanResult {
        Plan.compute(PlanInputs(cap: 1250, workdays: Self.dec, today: today ?? self.today, dayFraction: frac,
                                spendBeforeToday: before, spendNow: before + spent, baseline: baseline, autoRepace: auto))
    }

    // MARK: Auto re-pace words follow the Today row

    func testAutoStateMatchesTheTodayRow() {
        let before = share * 12  // on plan, so today's allowance is the share ($54)
        func check(_ spent: Double, _ frac: Double, _ want: PaceState, _ cells: (Int, Int), line: UInt = #line) {
            let p = plan(before: before, spent: spent, frac: frac, auto: true)
            let c = Plan.todayTenths(p)!
            XCTAssertEqual(c.filled, cells.0, line: line)
            XCTAssertEqual(c.pin, cells.1, line: line)
            XCTAssertEqual(p.state, want, line: line)
        }
        check(9, 0, .ahead, (2, 0))       // spent before the workday starts: the mark is behind the fill
        check(0, 0, .onPace, (0, 0))
        check(27, 0.5, .onPace, (5, 5))   // within half a cell of the mark
        check(30, 0.5, .ahead, (6, 5))
        check(21, 0.5, .behind, (4, 5))
        check(50, 1, .behind, (9, 10))    // end of the workday, a cell short
        // An allowance that rounds to $0 has no cells to compare.
        XCTAssertEqual(plan(before: 1249.8, spent: 0, frac: 0.5, auto: true).state, .onPace)
    }

    // MARK: Plan share

    func testPlanShareIsCapOverTheMonthsWorkdays() {
        XCTAssertEqual(Self.dec.count, 23)
        let p = plan(before: 652, spent: 27)
        XCTAssertEqual(p.originalShare, 54.3478, accuracy: 1e-3)
        XCTAssertEqual(p.share, p.originalShare)
        XCTAssertEqual(p.workdayIndex, 13)
        XCTAssertEqual(p.futureWorkdays.count, 10)
        XCTAssertEqual(p.workdaysLeft, 10.5, accuracy: 1e-9)
        XCTAssertEqual(p.planThroughYesterday, 12 * share, accuracy: 1e-9)
        XCTAssertEqual(p.mode, .even)
    }

    func testOnPace() {
        let p = plan(before: 652, spent: 27)
        XCTAssertEqual(p.state, .onPace)
        XCTAssertEqual(Rounded.today(p)?.allowance, 54)
        XCTAssertEqual(Rounded.today(p)?.left, 27)
        XCTAssertEqual(p.paceMarkDollars!, share / 2, accuracy: 1e-9)
    }

    // MARK: Carryover

    func testBehindCarriesTheUnspentPlanOntoToday() {
        let p = plan(before: 599, spent: 10)
        XCTAssertEqual(p.carryover, 12 * share - 599, accuracy: 1e-9)
        XCTAssertEqual(p.allowance!, share + p.carryover, accuracy: 1e-9)
        let t = Rounded.today(p)!
        XCTAssertEqual(t.share, 54)
        XCTAssertEqual(t.carry, 53)
        XCTAssertEqual(t.allowance, 107)
        XCTAssertEqual(t.left, 97)
        XCTAssertEqual(p.state, .behind)
        XCTAssertEqual(Rounded.workdays(p.workdaysDelta), "1.0")
        XCTAssertLessThan(p.workdaysDelta, 0)
        // Future days stay at the plan share.
        XCTAssertEqual(p.futureBudgets, Array(repeating: share, count: 10))
    }

    func testVeryBehindCarryover() {
        let p = plan(before: 450, spent: 10)
        let t = Rounded.today(p)!
        XCTAssertEqual(t.carry, 202)
        XCTAssertEqual(t.allowance, 256)
        XCTAssertEqual(t.left, 246)
        XCTAssertEqual(Rounded.workdays(p.workdaysDelta), "3.7")
    }

    func testNoCarryoverWhenAhead() {
        let p = plan(before: 685, spent: 49)
        XCTAssertEqual(p.carryover, 0)
        XCTAssertEqual(Rounded.today(p)?.allowance, 54)
    }

    // MARK: Workdays behind and ahead

    func testWorkdaysAheadAgreeWithTheOverAmount() {
        let ahead = plan(before: 685, spent: 49)
        XCTAssertEqual(ahead.overDollars, 685 - 12 * share, accuracy: 1e-9)
        XCTAssertEqual(Rounded.workdays(ahead.workdaysDelta), "0.6")
        XCTAssertEqual(ahead.state, .ahead)

        let veryAhead = plan(before: 920, spent: 20)
        XCTAssertEqual(Rounded.workdays(veryAhead.workdaysDelta), "4.9")
        XCTAssertEqual(veryAhead.state, .farAhead)

        // Today counts only past its allowance.
        let far = plan(before: 900, spent: 111)
        XCTAssertEqual(far.overDollars, (900 - 12 * share) + (111 - share), accuracy: 1e-9)
        XCTAssertEqual(Rounded.workdays(far.workdaysDelta), "5.6")
        XCTAssertEqual(far.state, .farAhead)
        XCTAssertTrue(far.overToday)
    }

    func testBehindButOverTodaysAllowanceIsNetAhead() {
        // $53 carried over; spending $120 today uses the carryover and $13 more.
        let p = plan(before: 599, spent: 120)
        XCTAssertTrue(p.overToday)
        XCTAssertEqual(p.overDollars, 120 - p.allowance!, accuracy: 1e-9)
        XCTAssertGreaterThan(p.workdaysDelta, 0)
    }

    func testPaceStateBoundaries() {
        XCTAssertEqual(Plan.state(diffDollars: -0.51 * share, share: share, cap: 1250), .behind)
        XCTAssertEqual(Plan.state(diffDollars: -0.5 * share, share: share, cap: 1250), .onPace)
        XCTAssertEqual(Plan.state(diffDollars: 0.5 * share, share: share, cap: 1250), .onPace)
        XCTAssertEqual(Plan.state(diffDollars: 0.51 * share, share: share, cap: 1250), .ahead)
        XCTAssertEqual(Plan.state(diffDollars: 250, share: share, cap: 1250), .ahead)
        XCTAssertEqual(Plan.state(diffDollars: 250.01, share: share, cap: 1250), .farAhead)
    }

    // MARK: End-of-month shrink

    func testOverspendComesOffTheEndRightToLeft() {
        let far = plan(before: 900, spent: 111)
        let b = far.futureBudgets
        XCTAssertEqual(b.count, 10)
        XCTAssertEqual(Array(b.suffix(5)), [0, 0, 0, 0, 0])
        XCTAssertEqual(b[4], 6 * share - far.overDollars, accuracy: 1e-9)
        XCTAssertEqual(Rounded.whole(b[4]), 22)
        XCTAssertEqual(Array(b.prefix(4)), Array(repeating: share, count: 4))
        XCTAssertEqual(Heights.futureHeight(b[9], scale: 2 * share), Heights.emptyFuture)
        XCTAssertEqual(Heights.futureHeight(b[4], scale: 2 * share), b[4] / (2 * share) * 52, accuracy: 1e-9)

        let veryAhead = plan(before: 920, spent: 20)
        XCTAssertEqual(Array(veryAhead.futureBudgets.suffix(4)), [0, 0, 0, 0])
        XCTAssertEqual(Rounded.whole(veryAhead.futureBudgets[5]), 4)
    }

    func testBehindDoesNotShrinkTheEnd() {
        XCTAssertEqual(plan(before: 450, spent: 10).futureBudgets.filter { $0 < share }.count, 0)
    }

    // MARK: Re-pace and Undo

    func testRepaceSpreadsTheShortfallOverEveryRemainingDay() {
        let before = plan(before: 450, spent: 10)
        let b = Plan.repace(PlanInputs(cap: 1250, workdays: Self.dec, today: today, dayFraction: 0.5,
                                       spendBeforeToday: 450, spendNow: 460), resetsAt: iso("2027-01-01T00:00:00Z"),
                            at: iso("2026-12-17T19:30:00Z"))
        let after = plan(before: 450, spent: 10, baseline: b)
        XCTAssertEqual(after.mode, .repaced)
        XCTAssertEqual(after.share, 800.0 / 11, accuracy: 1e-9)
        XCTAssertEqual(Rounded.delta(old: before.share, new: after.share), 19)
        XCTAssertEqual(after.carryover, 0)
        XCTAssertEqual(Rounded.today(after)?.allowance, 73)
        XCTAssertEqual(Rounded.today(after)?.left, 63)
        XCTAssertEqual(after.state, .onPace)
        XCTAssertTrue(after.repacedToday)
        XCTAssertEqual(after.paceMarkDollars!, 10, accuracy: 1e-9)  // the mark sits at today's spend
        XCTAssertEqual(after.futureBudgets, Array(repeating: after.share, count: 10))
        // Burned days, cap used and workdays left do not change.
        XCTAssertEqual(after.pastWorkdays, before.pastWorkdays)
        XCTAssertEqual(after.spendNow, before.spendNow)
        XCTAssertEqual(after.workdaysLeft, before.workdaysLeft)
        XCTAssertEqual(after.originalShare, before.originalShare)
    }

    func testRepaceWhenAheadRemovesBudgetFromEveryRemainingDay() {
        let before = plan(before: 920, spent: 20)
        let b = Baseline(date: today, spendBefore: 920, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date(),
                         spentAtRepace: 20, fractionAtRepace: 0.5)
        let after = plan(before: 920, spent: 20, baseline: b)
        XCTAssertEqual(after.share, 30, accuracy: 1e-9)
        XCTAssertEqual(Rounded.delta(old: before.share, new: after.share), -24)
        XCTAssertEqual(Rounded.today(after)?.left, 10)
        XCTAssertEqual(after.state, .onPace)
        XCTAssertEqual(after.futureBudgets.filter { $0 == 0 }.count, 0)
    }

    func testRepaceCarriesForwardOnLaterDays() {
        let b = Baseline(date: today, spendBefore: 450, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date())
        let next = plan(before: 520, spent: 0, frac: 0, baseline: b, today: Self.dec[13])
        XCTAssertEqual(next.planThroughYesterday, 450 + 800.0 / 11, accuracy: 1e-9)
        XCTAssertEqual(next.carryover, 450 + 800.0 / 11 - 520, accuracy: 1e-9)
        XCTAssertEqual(next.workdayIndex, 14)
    }

    func testUndoRestoresThePreviousPlan() {
        // Undo is "no baseline" again (or the one before it): the plan reads exactly as before.
        let original = plan(before: 450, spent: 10)
        let b = Baseline(date: today, spendBefore: 450, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date())
        XCTAssertNotEqual(plan(before: 450, spent: 10, baseline: b), original)
        XCTAssertEqual(plan(before: 450, spent: 10, baseline: nil), original)
    }

    func testABaselineAfterTodayIsIgnored() {
        let b = Baseline(date: Self.dec[20], spendBefore: 1000, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date())
        XCTAssertEqual(plan(before: 652, spent: 27, baseline: b).mode, .even)
    }

    // MARK: Auto re-pace

    func testAutoRepaceAtEndOfDayBehind() {
        let p = plan(before: 599, spent: 10, auto: true)
        XCTAssertEqual(p.mode, .autoEndOfDay)
        XCTAssertEqual(p.allowance!, 651.0 / 11, accuracy: 1e-9)
        XCTAssertEqual(Rounded.today(p)?.allowance, 59)
        XCTAssertEqual(Rounded.today(p)?.left, 49)
        XCTAssertEqual(p.carryover, 0)
        XCTAssertEqual(p.state, .behind)
        XCTAssertEqual(p.futureBudgets, Array(repeating: p.allowance!, count: 10))
    }

    func testAutoRepaceAhead() {
        let p = plan(before: 685, spent: 49, auto: true)
        XCTAssertEqual(Rounded.today(p)?.allowance, 51)
        XCTAssertEqual(Rounded.today(p)?.left, 2)
        XCTAssertEqual(p.state, .ahead)
    }

    func testAutoRepaceTriggersWhenTodayGoesOver() {
        let p = plan(before: 900, spent: 111, auto: true)
        XCTAssertEqual(p.mode, .autoWentOver)
        XCTAssertEqual(Rounded.today(p)?.allowance, 32)
        XCTAssertEqual(p.futureShare, 239.0 / 10, accuracy: 1e-9)
        XCTAssertEqual(Rounded.whole(p.futureShare), 24)
        XCTAssertEqual(p.share, p.futureShare)
        XCTAssertEqual(p.state, .farAhead)
        // Never a carryover block or a shortened end-of-month day.
        XCTAssertEqual(p.futureBudgets, Array(repeating: p.futureShare, count: 10))
        // Updates live as spending continues.
        XCTAssertEqual(plan(before: 900, spent: 131, auto: true).futureShare, 219.0 / 10, accuracy: 1e-9)
    }

    func testAutoRepaceTriggersAtFivePM() {
        let midday = plan(before: 599, spent: 40, frac: 0.5, auto: true)
        let evening = plan(before: 599, spent: 40, frac: 1, auto: true)
        XCTAssertEqual(midday.futureShare, 651.0 / 11, accuracy: 1e-9)
        XCTAssertEqual(evening.futureShare, (1250 - 639.0) / 10, accuracy: 1e-9)
        XCTAssertEqual(evening.share, evening.futureShare)
        XCTAssertEqual(evening.mode, .autoEndOfDay)
    }

    func testAutoRepaceOnTheFirstWorkdayIsTheEvenShare() {
        let p = plan(before: 0, spent: 9, frac: 0.14, auto: true, today: Self.dec[0])
        XCTAssertEqual(p.mode, .even)
        XCTAssertEqual(p.allowance!, share, accuracy: 1e-9)
    }

    func testAutoModeIgnoresAManualBaseline() {
        let b = Baseline(date: today, spendBefore: 100, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date())
        XCTAssertEqual(plan(before: 599, spent: 10, baseline: b, auto: true).allowance!, 651.0 / 11, accuracy: 1e-9)
    }

    // MARK: Rounding

    func testRoundingAddsUpAsDisplayed() {
        XCTAssertEqual(Rounded.whole(0.5), 1)
        XCTAssertEqual(Rounded.whole(2.5), 3)
        XCTAssertEqual(Rounded.whole(54.35), 54)
        XCTAssertEqual(Rounded.whole(107.55), 108)
        // But the allowance shown is the rounded share plus the rounded carryover.
        XCTAssertEqual(Rounded.Today(share: 54, carry: 53, spent: 10).allowance, 107)
        XCTAssertEqual(Rounded.delta(old: 54.35, new: 72.73), 19)
        XCTAssertEqual(Rounded.delta(old: 54.35, new: 72.4), 18)
        XCTAssertEqual(Rounded.workdays(-0.978), "1.0")
        XCTAssertEqual(Rounded.workdays(5.6), "5.6")
        XCTAssertEqual(Rounded.workdaysLeft(10.5), "10.5")
        XCTAssertEqual(Rounded.workdaysLeft(19), "19")
        XCTAssertEqual(Rounded.workdaysLeft(18 + (1 - 0.1389)), "18.9")
        // "$N over" is the rounded spend minus the rounded allowance.
        let far = Rounded.today(plan(before: 900, spent: 111))!
        XCTAssertEqual(far.spent - far.allowance, 57)
    }

    // MARK: Height scale

    func testHeightScaleUsesTheOriginalShareOrTheTallestPastDay() {
        XCTAssertEqual(Heights.scale(originalShare: share, pastSpends: [40, 90]), 2 * share, accuracy: 1e-9)
        XCTAssertEqual(Heights.scale(originalShare: share, pastSpends: [40, 200]), 200)
        // An even-share day sits near 19 pt.
        XCTAssertEqual(Heights.height(share, scale: 2 * share), 26, accuracy: 1e-9)
        XCTAssertEqual(Heights.height(0, scale: 2 * share), 2)
        XCTAssertEqual(Heights.height(2 * share, scale: 2 * share), 52)
    }

    func testHeightScaleIncludesTodaysColumn() {
        // Today's allowance 2.85x the share sets the top; a shorter today leaves it alone.
        XCTAssertEqual(Heights.scale(originalShare: share, pastSpends: [40, 90], today: 2.85 * share), 2.85 * share, accuracy: 1e-9)
        XCTAssertEqual(Heights.scale(originalShare: share, pastSpends: [40, 90], today: 1.9 * share), 2 * share, accuracy: 1e-9)
        XCTAssertEqual(Heights.scale(originalShare: share, pastSpends: [40, 300], today: 250), 300)
        XCTAssertEqual(Heights.height(2.85 * share, scale: 2.85 * share), 52)
    }

    func testPastHeightsStayFixedAcrossARepace() {
        let before = plan(before: 450, spent: 10)
        let b = Baseline(date: today, spendBefore: 450, resetsAt: iso("2027-01-01T00:00:00Z"), setAt: Date())
        let after = plan(before: 450, spent: 10, baseline: b)
        let past: [Double] = [30, 41, 25, 38, 44, 29, 35, 40, 33, 39, 47, 49]
        let s1 = Heights.scale(originalShare: before.originalShare, pastSpends: past)
        let s2 = Heights.scale(originalShare: after.originalShare, pastSpends: past)
        XCTAssertEqual(s1, s2)
        XCTAssertEqual(past.map { Heights.height($0, scale: s1) }, past.map { Heights.height($0, scale: s2) })
        XCTAssertNotEqual(before.share, after.share)
    }

    // MARK: Month reset

    func testNewMonthWorkdaysAndEvenShare() {
        let cal = WorkCalendar(daysOff: ["2027-01-01", "2027-01-18"])
        let jan = cal.cycleWorkdays(resetsAt: iso("2027-02-01T00:00:00Z"))!
        XCTAssertEqual(jan.count, 19)
        XCTAssertEqual(jan.first, "2027-01-04")
        XCTAssertEqual(jan.last, "2027-01-29")

        // Dec 31, 7:30 PM Denver is already the new cycle, before its first workday.
        let eve = Plan.compute(PlanInputs(cap: 1250, workdays: jan, today: "2026-12-31", dayFraction: 1,
                                          spendBeforeToday: 0, spendNow: 0))
        XCTAssertTrue(eve.beforeFirstWorkday)
        XCTAssertFalse(eve.isWorkday)
        XCTAssertEqual(Rounded.whole(eve.share), 66)
        XCTAssertEqual(eve.workdaysLeft, 19)
        XCTAssertNil(eve.allowance)

        // Mon Jan 4, 9:15 AM, $9 spent: workday 1, no burned days, on pace.
        let first = Plan.compute(PlanInputs(cap: 1250, workdays: jan, today: "2027-01-04", dayFraction: 1.25 / 9,
                                            spendBeforeToday: 0, spendNow: 9))
        XCTAssertEqual(first.workdayIndex, 1)
        XCTAssertTrue(first.pastWorkdays.isEmpty)
        XCTAssertEqual(first.state, .onPace)
        XCTAssertEqual(Rounded.today(first)?.allowance, 66)
        XCTAssertEqual(Rounded.today(first)?.left, 57)
        XCTAssertEqual(Rounded.workdaysLeft(first.workdaysLeft), "18.9")
        XCTAssertEqual(first.carryover, 0)
    }

    func testCapUsedUp() {
        let p = plan(before: 1179, spent: 111)
        XCTAssertTrue(p.capUsedUp)
        XCTAssertEqual(p.capLeft, -40, accuracy: 1e-9)
    }

    /// The even-share line sits at exactly 26 pt (half of 52) while every bar is at or below
    /// 2x the share; a taller bar pushes it lower and itself reaches the 52 pt top.
    func testScaleLineAtHalfUntilATallerBar() {
        let share = 50.0
        let low = Heights.scale(originalShare: share, pastSpends: [20, 100, 60], today: 99)
        XCTAssertEqual(Heights.height(share, scale: low), 26, accuracy: 1e-9)
        XCTAssertEqual(Heights.height(100, scale: low), 52, accuracy: 1e-9)

        let tall = Heights.scale(originalShare: share, pastSpends: [20, 130, 60], today: 40)
        XCTAssertLessThan(Heights.height(share, scale: tall), 26)
        XCTAssertEqual(Heights.height(share, scale: tall), 20, accuracy: 1e-9)
        XCTAssertEqual(Heights.height(130, scale: tall), 52, accuracy: 1e-9)

        let todayTall = Heights.scale(originalShare: share, pastSpends: [20, 60], today: 160)
        XCTAssertEqual(Heights.height(160, scale: todayTall), 52, accuracy: 1e-9)
        XCTAssertLessThan(Heights.height(share, scale: todayTall), 26)

        // Colors keep the fixed scale: a bar at 1.5x the share is 1.5x the color line.
        XCTAssertEqual(Heights.colorHeight(1.5 * share, originalShare: share), 1.5 * Heights.colorLine, accuracy: 1e-9)
        XCTAssertEqual(Heights.colorLine, 19.2, accuracy: 1e-9)
    }
}
