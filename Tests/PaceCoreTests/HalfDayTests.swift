import XCTest
@testable import PaceCore

/// Half days: a half day counts as 0.5 workday in every sum of workdays. December 2026,
/// $1,250 cap, 23 weekdays with Thu Dec 24 a half day, so 22.5 workdays and an even
/// share of $1,250 / 22.5 = $55.56 (it is $54.35 with no half day).
final class HalfDayTests: XCTestCase {
    static let dec = PlanTests.dec
    let half: Set<String> = ["2026-12-24"]
    let share = 1250.0 / 22.5            // 55.5556
    let thu17 = "2026-12-17"             // workday 13
    let thu24 = "2026-12-24"             // workday 18, the half day

    func plan(today: String, before: Double, spent: Double, frac: Double, baseline: Baseline? = nil,
              auto: Bool = false, half: Set<String>? = nil) -> PlanResult {
        Plan.compute(PlanInputs(cap: 1250, workdays: Self.dec, today: today, dayFraction: frac,
                                spendBeforeToday: before, spendNow: before + spent, baseline: baseline,
                                autoRepace: auto, halfDays: half ?? self.half))
    }

    // MARK: Even share

    func testEvenShareCountsTheHalfDayAsHalf() {
        let none = plan(today: thu17, before: 652, spent: 27, frac: 0.5, half: [])
        XCTAssertEqual(none.share, 54.3478, accuracy: 1e-4)
        XCTAssertEqual(Rounded.whole(none.share), 54)
        let p = plan(today: thu17, before: 652, spent: 27, frac: 0.5)
        XCTAssertEqual(p.share, 55.5556, accuracy: 1e-4)
        XCTAssertEqual(Rounded.whole(p.share), 56)
        XCTAssertEqual(p.workdaysWeight, 22.5)
        XCTAssertEqual(p.workdaysTotal, 23)
        // Ten future workdays, one of them half: 9.5, plus half of today.
        XCTAssertEqual(p.workdaysLeft, 10.0, accuracy: 1e-9)
        XCTAssertEqual(p.planThroughYesterday, 12 * share, accuracy: 1e-9)   // $666.67
        XCTAssertEqual(p.todayShare!, share, accuracy: 1e-9)
    }

    // MARK: Today on a half day

    func testHalfDayAllowanceIsHalfTheShare() {
        let p = plan(today: thu24, before: 17 * share, spent: 5, frac: 0.5)
        XCTAssertEqual(p.todayWeight, 0.5)
        XCTAssertEqual(p.todayShare!, 27.7778, accuracy: 1e-4)
        XCTAssertEqual(p.allowance!, 27.7778, accuracy: 1e-4)
        XCTAssertEqual(p.carryover, 0, accuracy: 1e-9)
        XCTAssertEqual(p.paceMarkDollars!, 13.8889, accuracy: 1e-4)
        XCTAssertEqual(Rounded.today(p)!.allowance, 28)
        XCTAssertEqual(Rounded.today(p)!.left, 23)
        // Dec 25 and 28-31 (5), plus the unspent half of today's half day (0.25).
        XCTAssertEqual(p.workdaysLeft, 5.25, accuracy: 1e-9)
    }

    func testHalfDayWorkdayEndsAtTheMidpointOfWorkHours() {
        let cal = WorkCalendar(daysOff: [], halfDays: half)
        XCTAssertEqual(cal.halfDayEnd, 12.5)
        XCTAssertEqual(cal.dayFraction(hours: 10.25, on: thu24), 0.5, accuracy: 1e-9)
        XCTAssertEqual(cal.dayFraction(hours: 12.5, on: thu24), 1)
        XCTAssertEqual(cal.dayFraction(hours: 15, on: thu24), 1)
        XCTAssertEqual(cal.dayFraction(hours: 12.5, on: thu17), 0.5, accuracy: 1e-9)
        XCTAssertEqual(cal.weight(thu24), 0.5)
        XCTAssertEqual(cal.weight(thu17), 1)
        XCTAssertEqual(cal.weight("2026-12-26"), 0)
        // At 12:30 PM Denver on Dec 24 the half day is done: 17.5 of 22.5 workdays.
        let resets = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!
        let at = ISO8601DateFormatter().date(from: "2026-12-24T19:30:00Z")!
        XCTAssertEqual(cal.expectedFraction(resetsAt: resets, at: at), 17.5 / 22.5, accuracy: 1e-9)
        // A half day that is also a full day off is a day off.
        XCTAssertEqual(WorkCalendar(daysOff: [thu24], halfDays: half).weight(thu24), 0)
    }

    // MARK: Carryover

    func testCarryoverOntoAHalfDay() {
        let p = plan(today: thu24, before: 900, spent: 0, frac: 0.5)
        XCTAssertEqual(p.planThroughYesterday, 944.4444, accuracy: 1e-4)
        XCTAssertEqual(p.carryover, 44.4444, accuracy: 1e-4)
        XCTAssertEqual(p.allowance!, 72.2222, accuracy: 1e-4)
        let t = Rounded.today(p)!
        XCTAssertEqual(t.share, 28)
        XCTAssertEqual(t.carry, 44)
        XCTAssertEqual(t.allowance, 72)
        // Behind: $44.44 of unspent plan is 0.8 of a $55.56 workday.
        XCTAssertEqual(p.state, .behind)
        XCTAssertEqual(p.workdaysDelta, -0.8, accuracy: 1e-9)   // -44.44 / 55.56
        XCTAssertEqual(Rounded.workdays(p.workdaysDelta), "0.8")
    }

    // MARK: End-of-month shrink

    func testFutureBudgetsHalveTheHalfDayAndShrinkFromTheEnd() {
        let even = plan(today: thu17, before: 12 * share, spent: 10, frac: 0.5)
        XCTAssertEqual(even.futureWorkdays[4], thu24)
        XCTAssertEqual(even.futureBudgets.count, 10)
        XCTAssertEqual(even.futureBudgets[4], 27.7778, accuracy: 1e-4)
        XCTAssertEqual(even.futureBudgets[0], 55.5556, accuracy: 1e-4)
        XCTAssertEqual(even.futureBudgets.reduce(0, +), 9.5 * share, accuracy: 1e-6)

        // $300 over: Dec 31, 30, 29, 28 and 25 go to $0 ($277.78), and the half day keeps $5.56.
        let over = plan(today: thu17, before: 12 * share + 300, spent: 10, frac: 0.5)
        XCTAssertEqual(over.overDollars, 300, accuracy: 1e-6)
        XCTAssertEqual(over.workdaysDelta, 5.4, accuracy: 1e-9)
        XCTAssertEqual(Array(over.futureBudgets[5...]), [0, 0, 0, 0, 0])
        XCTAssertEqual(over.futureBudgets[4], 5.5556, accuracy: 1e-4)
        XCTAssertEqual(over.futureBudgets[3], share, accuracy: 1e-9)
        XCTAssertEqual(over.state, .farAhead)
    }

    // MARK: Re-pace

    func testRepaceSpreadsOverHalfDaysAsHalf() {
        let b = Baseline(date: thu17, spendBefore: 700, resetsAt: Date(), setAt: Date())
        let p = plan(today: thu17, before: 700, spent: 0, frac: 0.25, baseline: b)
        // Dec 17 through 31: 11 workdays with one half = 10.5; $550 / 10.5 = $52.38.
        XCTAssertEqual(p.mode, .repaced)
        XCTAssertEqual(p.share, 52.3810, accuracy: 1e-4)
        XCTAssertEqual(Rounded.whole(p.share), 52)
        // On the half day itself: planned through Dec 23 is 700 + 5 x 52.38, today gets $26.19.
        let onHalf = plan(today: thu24, before: 700 + 5 * p.share, spent: 0, frac: 0, baseline: b)
        XCTAssertEqual(onHalf.planThroughYesterday, 961.9048, accuracy: 1e-4)
        XCTAssertEqual(onHalf.todayShare!, 26.1905, accuracy: 1e-4)
        XCTAssertEqual(onHalf.carryover, 0, accuracy: 1e-9)
        XCTAssertEqual(onHalf.futureBudgets, Array(repeating: p.share, count: 5))
    }

    func testRepaceOnTheHalfDayItselfMovesTheMarkFromTheSpendAtThatMoment() {
        let b = Baseline(date: thu24, spendBefore: 900, resetsAt: Date(), setAt: Date(), spentAtRepace: 10, fractionAtRepace: 0.5)
        let p = plan(today: thu24, before: 900, spent: 10, frac: 0.75, baseline: b)
        // Dec 24 (0.5) + 5 workdays = 5.5; $350 / 5.5 = $63.64; today's half is $31.82.
        XCTAssertEqual(p.share, 63.6364, accuracy: 1e-4)
        XCTAssertEqual(p.todayShare!, 31.8182, accuracy: 1e-4)
        XCTAssertTrue(p.repacedToday)
        // Halfway from the re-pace to the end of the half day: 10 + (31.82 - 10) / 2.
        XCTAssertEqual(p.paceMarkDollars!, 20.9091, accuracy: 1e-4)
    }

    // MARK: Auto re-pace

    func testAutoRepaceOnAHalfDay() {
        let p = plan(today: thu24, before: 900, spent: 20, frac: 0.5, auto: true)
        // $350 over 5.5 workdays = $63.64 a workday; the half day gets $31.82.
        XCTAssertEqual(p.share, 63.6364, accuracy: 1e-4)
        XCTAssertEqual(p.allowance!, 31.8182, accuracy: 1e-4)
        XCTAssertEqual(p.paceMarkDollars!, 15.9091, accuracy: 1e-4)
        XCTAssertEqual(p.mode, .autoEndOfDay)
        // $20 of $32 fills 6 cells with the pace mark at 5: ahead, as the row shows.
        XCTAssertEqual(p.state, .ahead)
        XCTAssertEqual(p.futureBudgets, Array(repeating: p.share, count: 5))
    }

    func testAutoRepaceGoingOverOnAHalfDay() {
        let p = plan(today: thu24, before: 900, spent: 40, frac: 0.5, auto: true)
        XCTAssertEqual(p.mode, .autoWentOver)
        XCTAssertEqual(p.overDollars, 40 - 31.8182, accuracy: 1e-4)
        // What is left ($310) over the 5 workdays after today: $62.00.
        XCTAssertEqual(p.futureShare, 62, accuracy: 1e-9)
        XCTAssertEqual(p.futureBudgets, Array(repeating: 62, count: 5))
    }

    func testAutoRepaceAtTheEndOfADayGivesTheHalfDayHalf() {
        let p = plan(today: thu17, before: 700, spent: 20, frac: 1, auto: true)
        // $530 left over Dec 18-31: 9.5 workdays, $55.79 each; Dec 24 gets $27.89.
        XCTAssertEqual(p.futureShare, 55.7895, accuracy: 1e-4)
        XCTAssertEqual(p.futureBudgets[4], 27.8947, accuracy: 1e-4)
        XCTAssertEqual(p.futureBudgets.reduce(0, +), 530, accuracy: 1e-6)
        // Earlier in the day the allowance was $550 / 10.5 = $52.38.
        let morning = plan(today: thu17, before: 700, spent: 20, frac: 0.5, auto: true)
        XCTAssertEqual(morning.allowance!, 52.3810, accuracy: 1e-4)
    }

    // MARK: Days-off file

    func testDaysOffFileWithoutHalfDaysStillReads() throws {
        let old = #"{"added":["2026-12-21"],"removed":["2026-12-25"]}"#.data(using: .utf8)!
        let d = try JSONDecoder().decode(DaysOff.self, from: old)
        XCTAssertEqual(d.added, ["2026-12-21"])
        XCTAssertEqual(d.removed, ["2026-12-25"])
        XCTAssertEqual(d.half, [])
        // Without half days the file is written exactly as before (no "half" key).
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(d)) as! [String: Any]
        XCTAssertNil(again["half"])
        var withHalf = d
        withHalf.addHalf("2026-12-24")
        let back = try JSONDecoder().decode(DaysOff.self, from: JSONEncoder().encode(withHalf))
        XCTAssertEqual(back, withHalf)
        XCTAssertEqual(back.half, ["2026-12-24"])
    }

    func testHalfDayRules() {
        var d = DaysOff()
        d.addHalf(thu24)
        // What was added by hand has the lowest priority: a file day off wins.
        XCTAssertEqual(d.resolve(file: [thu24, "2026-12-25"]).off, [thu24, "2026-12-25"])
        XCTAssertEqual(d.resolve(file: ["2026-12-25"]).half, [thu24])
        d.add(thu24)
        XCTAssertEqual(d.half, [])
        XCTAssertEqual(d.added, [thu24])
        d.addHalf(thu24)
        XCTAssertEqual(d.added, [])
        // Removing deletes the entry; it does not mark the day worked.
        d.remove(thu24)
        XCTAssertEqual(d.half, [])
        XCTAssertEqual(d.removed, [])
        // A calendar half day loses to a holiday and to "work this day anyway".
        d.workAnyway("2026-12-23")
        let r = d.resolve(higher: ["2026-12-22"], calendarHalf: [thu24, "2026-12-23", "2026-12-22"])
        XCTAssertEqual(r.half, [thu24])
        XCTAssertEqual(r.off, ["2026-12-22"])
        d.addHalf("2026-12-21")
        d.clearHalf("2026-12-21")
        XCTAssertEqual(d.half, [])
    }
}
