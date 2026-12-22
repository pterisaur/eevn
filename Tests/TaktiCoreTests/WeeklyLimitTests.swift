import Foundation
import PaceCore
import XCTest
@testable import TaktiCore

/// A weekly limit (Max and similar plans): which plan an account is on, the week's partial days,
/// early resets, and words in percent. Numbers are made up.
final class WeeklyLimitTests: XCTestCase {
    static let denver = TimeZone(identifier: "America/Denver")!

    func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = Self.denver
        return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    var reset: Date { at(24, 15) }

    var settings: Settings {
        var s = Settings()
        s.noWorkDaysFile = ""
        s.timeZoneID = "America/Denver"
        s.onWeeklyPlan = true
        return s
    }

    func reading(_ used: Double, _ t: Date, resets: Date? = nil) -> Reading {
        var r = Reading(takenAt: t, usedDollars: used, limitDollars: 100, source: "oauth", resetsAt: resets ?? reset)
        r.plan = .weekly
        r.weekly = WeeklyDetails(apps: [.init(name: "Claude Code", percent: 8)], models: [.init(name: "Fable", percent: 0)], extraUsage: .init(on: false))
        return r
    }

    func entry(_ used: Double, _ t: Date, resets: Date? = nil) -> HistoryEntry {
        var h = HistoryEntry(t: t, used: used, limit: 100, source: "oauth")
        h.plan = .weekly
        h.resetsAt = resets ?? reset
        return h
    }

    func status(_ used: Double, _ now: Date, _ history: [HistoryEntry], settings s: Settings? = nil, resets: Date? = nil) -> Status {
        let r = reading(used, now.addingTimeInterval(-60), resets: resets)
        let set = s ?? settings
        let series = DailySeries.build(reading: r, history: history, local: nil, calendar: set.calendar(now: now), now: now)
        return StatusBuilder.build(file: ReadingFile(reading: r, fetch: .init()), settings: set, history: history, localToday: nil, series: series, now: now)
    }

    /// 3.2% on Thursday, 14.3% on Friday.
    var past: [HistoryEntry] {
        [entry(0, at(17, 15, 2)), entry(3.2, at(17, 23, 58)), entry(3.2, at(18, 0, 5)), entry(17.5, at(18, 23, 58)), entry(17.5, at(19, 0, 5))]
    }

    // MARK: Which plan

    func json(week: String, extra: String) -> Data {
        Data("""
        {"five_hour": null, "seven_day": \(week), "extra_usage": \(extra),
         "limits": [{"kind": "weekly_all", "percent": 14, "percent_precise": 13.3, "resets_at": "2026-12-24T22:00:00.412+00:00"},
                    {"kind": "weekly_scoped", "percent": 0, "percent_precise": 0.0, "scope": {"model": {"id": null, "display_name": "Fable"}}}],
         "seven_day_breakdown": {"rows": [{"key": "claude_code", "display_name": "Claude Code", "percent_of_limit": 8},
                                          {"key": "other", "display_name": "Other", "percent_of_limit": 0}]}}
        """.utf8)
    }
    let week = #"{"utilization": 13, "utilization_precise": 13.3, "resets_at": "2026-12-24T21:59:59.812+00:00"}"#
    let off = #"{"is_enabled": false, "monthly_limit": null, "used_credits": null}"#
    let on = #"{"is_enabled": true, "monthly_limit": 125000, "used_credits": 67900}"#

    func testWeeklyPlanIsReadFromTheAccount() throws {
        let r = try OAuthUsage.parse(json(week: week, extra: off), at: at(19, 12), subscription: "max")
        XCTAssertTrue(r.isWeekly)
        XCTAssertEqual(r.usedDollars, 13.3, accuracy: 0.001)
        XCTAssertEqual(r.limitDollars, 100)
        XCTAssertEqual(r.resetsAt, reset)
        XCTAssertEqual(r.weekly?.apps, [.init(name: "Claude Code", percent: 8)])
        XCTAssertEqual(r.weekly?.models, [.init(name: "Fable", percent: 0)])
        XCTAssertNil(r.weekly?.fiveHourPercent)
        XCTAssertEqual(r.weekly?.extraUsage, .init(on: false))
    }

    func testExtraUsageOnAWeeklyPlanIsNotTheCap() throws {
        let r = try OAuthUsage.parse(json(week: week, extra: on), at: at(19, 12), subscription: "max")
        XCTAssertTrue(r.isWeekly)
        XCTAssertEqual(r.weekly?.extraUsage, .init(on: true, usedDollars: 679, limitDollars: 1250))
    }

    func testEnterpriseKeepsItsCapEvenWithAWeekReported() throws {
        for sub in ["enterprise", nil] as [String?] {
            let r = try OAuthUsage.parse(json(week: week, extra: on), at: at(19, 12), subscription: sub)
            XCTAssertFalse(r.isWeekly)
            XCTAssertEqual(r.usedDollars, 679)
            XCTAssertEqual(r.limitDollars, 1250)
        }
    }

    func testPlanNames() {
        XCTAssertEqual(ClaudeCredentials(accessToken: "x", expiresAt: nil, subscription: "max", tier: "default_claude_max_20x").planName, "Max 20x")
        XCTAssertEqual(ClaudeCredentials(accessToken: "x", expiresAt: nil, subscription: "enterprise", tier: "default_raven").planName, "Enterprise")
        XCTAssertNil(ClaudeCredentials(accessToken: "x", expiresAt: nil).planName)
    }

    func testOldFilesStillLoadAsMonthly() throws {
        let old = Data(#"{"takenAt":"2026-12-17T19:28:00Z","usedDollars":679,"limitDollars":1250,"source":"oauth","resetsAt":"2027-01-01T00:00:00Z"}"#.utf8)
        XCTAssertFalse(try JSON.decoder.decode(Reading.self, from: old).isWeekly)
        let h = try JSON.decoder.decode(HistoryEntry.self, from: Data(#"{"t":"2026-12-17T19:28:00Z","used":679,"limit":1250,"source":"oauth"}"#.utf8))
        XCTAssertNil(h.plan)
    }

    // MARK: The week

    func testPartialDaysCountByTheirWorkHours() {
        let w = WeekCycle(resetsAt: reset, calendar: settings.calendar(now: at(19, 12)))
        XCTAssertEqual(w.days.count, 8)
        XCTAssertEqual(w.weight("2026-12-17"), 2.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(w.weight("2026-12-19"), 1)
        XCTAssertEqual(w.weight("2026-12-24"), 7.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(w.weekTotal, 7, accuracy: 1e-9)
        XCTAssertEqual(w.dayFraction(at(24, 11, 30)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(w.dayFraction(at(17, 15, 30)), 0.25, accuracy: 1e-9)
    }

    func testAResetAtMidnightOrOutsideWorkHoursLeavesNoEmptyDay() {
        let w = WeekCycle(resetsAt: at(24, 6), calendar: settings.calendar(now: at(19, 12)))
        XCTAssertEqual(w.days.first, "2026-12-17")
        XCTAssertEqual(w.days.last, "2026-12-23")
        XCTAssertEqual(w.weekTotal, 7, accuracy: 1e-9)
    }

    func testTheDesignsNumbers() {
        let s = status(23.9, at(19, 12, 30), past)
        XCTAssertEqual(s.display.headline, "55% of today left")
        XCTAssertEqual(s.display.paceLines, ["8% of your week \u{2022} on pace"])
        XCTAssertEqual(s.display.todayLabel, "Today 45% used")
        XCTAssertEqual(s.display.caption, "Day 3 of 8 \u{2022} height is each day\u{2019}s use")
        XCTAssertEqual(s.menuText, "55%")
        XCTAssertEqual(s.display.rows?.map(\.label), ["Weekly limit used", "Fable limit used", "Days left", "Resets", "Reading"])
        XCTAssertEqual(s.display.rows?.map(\.value).prefix(4), ["24%", "0%", "5.3", "Dec 24 at 3 PM"])
        XCTAssertEqual(ChatLine.oneLine(text: s.line, row: s.row).replacingOccurrences(of: "\u{00A0}", with: " "),
                       "\u{1F7E3} Claude limit  " + s.row! + "  45% of today used  \u{2022}  on pace")
    }

    func testResetDayHasASmallerShare() {
        var h = past
        for d in 19...23 { h.append(entry(17.5 + Double(d - 18) * 14.28, at(d, 23, 58))) }
        let s = status(93.9, at(24, 11, 30), h)
        XCTAssertEqual(s.display.todayLabel, "Today 45% used")
        XCTAssertEqual(s.display.caption, "Day 8 of 8 \u{2022} height is each day\u{2019}s use")
        XCTAssertEqual(s.display.workdaysLeft, "0.4")
    }

    func testUsedUp() {
        let s = status(100, at(21, 12, 30), past + [entry(82, at(20, 23, 58))])
        XCTAssertEqual(s.display.headline, "0% left this week")
        XCTAssertEqual(s.display.todayLabel, "Today \u{2022} weekly limit used up")
        XCTAssertTrue(s.line.contains("Claude limit: weekly limit used up"))
    }

    func testFirstDaySaysNewWeek() {
        let next = at(24, 15).addingTimeInterval(WeekCycle.length)
        let s = status(0, at(24, 15, 5), [entry(99, at(24, 14, 50))], resets: next)
        XCTAssertTrue(s.line.contains("Claude limit: new week  \u{2022}  0% used  \u{2022}  resets Dec 31 at 3 PM"), s.line)
        XCTAssertNil(s.row)
        XCTAssertEqual(s.plan?.spendBeforeToday, 0)
    }

    func testAReadingFromLastWeekIsNotPacedAfterTheReset() {
        let s = status(60, at(24, 18), past)
        XCTAssertEqual(s.menuText, "\u{2013}")
        XCTAssertEqual(s.display.headline, "Week done")
        XCTAssertTrue(s.line.contains("waiting for a new reading"))
    }

    // MARK: Early reset

    func testEarlyResetStartsAFreshCount() {
        let h = past + [entry(20, at(19, 9, 55)), entry(0, at(19, 10))]
        let s = status(5, at(19, 12, 30), h)
        XCTAssertEqual(s.display.caption, "Limit reset early, today at 10 AM \u{2022} fresh count")
        XCTAssertEqual(s.today!.spentDollars, 5, accuracy: 0.001)
        XCTAssertEqual(s.today!.carryoverDollars, 0, accuracy: 0.001)
        // 7 of Saturday's 9 work hours, four days, and 7 hours of Thursday: 5.56 days.
        XCTAssertEqual(s.plan!.share, 100 / (7.0 / 9 + 4 + 7.0 / 9), accuracy: 0.01)
        let set = settings
        let now = at(19, 12, 30)
        let series = DailySeries.build(reading: reading(5, now), history: h, local: nil, calendar: set.calendar(now: now), now: now)
        let chart = ChartModel.build(plan: s.plan!, series: series)
        XCTAssertEqual(chart.days.map(\.faded), [true, true, false, false, false, false, false, false])
        XCTAssertEqual(chart.days.count, 8)
        XCTAssertTrue(chart.days[1].tooltip.hasSuffix("before the reset"))
    }

    func testASmallCorrectionIsNotAReset() {
        let s = status(23.4, at(19, 12, 30), past + [entry(24, at(19, 12))])
        XCTAssertNil(s.plan?.earlyReset)
        XCTAssertEqual(s.display.caption, "Day 3 of 8 \u{2022} height is each day\u{2019}s use")
    }

    // MARK: Plans never mix

    func testDollarHistoryNeverEntersTheWeek() {
        let dollars = HistoryEntry(t: at(18, 12), used: 679, limit: 1250, source: "oauth")
        XCTAssertEqual(status(23.9, at(19, 12, 30), [dollars] + past).today, status(23.9, at(19, 12, 30), past).today)
    }

    func testPercentHistoryNeverEntersTheMonth() {
        var s = settings
        s.onWeeklyPlan = false
        let r = Reading(takenAt: at(18, 12), usedDollars: 679, limitDollars: 1250, source: "oauth")
        func build(_ h: [HistoryEntry]) -> Status {
            StatusBuilder.build(file: ReadingFile(reading: r, fetch: .init()), settings: s, history: h, localToday: nil, now: at(18, 12, 5))
        }
        let month = [HistoryEntry(t: at(17, 23, 59), used: 650, limit: 1250, source: "oauth")]
        XCTAssertEqual(build(month).today, build(month + [entry(17, at(17, 23, 58))]).today)
    }

    func testAFirstReadingMidWeekIsSpreadAndMarked() {
        let s = status(14, at(19, 12, 30), [])
        XCTAssertEqual(s.today?.spentBasis, .spreadOverWorkHours)
        XCTAssertEqual(s.today!.spentDollars + s.today!.spendBeforeTodayDollars, 14, accuracy: 0.02)
        let now = at(19, 12, 30)
        let series = DailySeries.build(reading: reading(14, now), history: [], local: nil, calendar: settings.calendar(now: now), now: now)
        XCTAssertTrue(series.allSatisfy(\.estimated))
    }

    // MARK: Days off

    func testWeekendsCountUnlessChosen() throws {
        XCTAssertEqual(settings.regularDaysOffSet, [])
        // A file saved by an earlier version holds Saturday and Sunday for the monthly cap.
        var s = try JSON.decoder.decode(Settings.self, from: Data(#"{"regularDaysOff":[1,7]}"#.utf8))
        XCTAssertEqual(s.regularDaysOffSet, [1, 7])
        s.onWeeklyPlan = true
        XCTAssertEqual(s.regularDaysOffSet, [])
        s.activeRegularDaysOff = [1]
        XCTAssertEqual(s.regularDaysOff, [1, 7])
        let back = try JSON.decoder.decode(Settings.self, from: JSON.encoder.encode(s))
        XCTAssertEqual(back.weeklyRegularDaysOff, [1])
        XCTAssertEqual(back.regularDaysOff, [1, 7])
    }

    func testChosenDaysOffAreSkipped() {
        var s = settings
        s.weeklyRegularDaysOff = [1, 7]
        let st = status(18, at(19, 12, 30), past, settings: s)
        XCTAssertEqual(st.plan?.workdaysTotal, 6)
        XCTAssertEqual(st.state, "offDay")
        XCTAssertFalse(st.line.contains("workday"))
    }

    // MARK: Words

    func testNoDollarsMonthsOrWorkdays() {
        var auto = settings
        auto.autoRepace = true
        var off = settings
        off.weeklyRegularDaysOff = [1, 7]
        let all = [status(23.9, at(19, 12, 30), past), status(19, at(19, 12, 30), past), status(48, at(19, 12, 30), past),
                   status(100, at(19, 12, 30), past), status(5, at(19, 12, 30), past + [entry(0, at(19, 10))]),
                   status(48, at(19, 12, 30), past, settings: auto), status(19, at(19, 12, 30), past, settings: auto),
                   status(18, at(19, 12, 30), past, settings: off), status(60, at(24, 18), past)]
        for s in all {
            let d = s.display
            let chart = ChartModel.build(plan: s.plan!, series: [])
            let words = [d.headline, d.caption, d.todayLabel, d.notice ?? "", d.capUsed, d.workdaysLeft, s.line, s.row ?? "", s.menuText]
                + d.paceLines + d.noteLines + (d.rows ?? []).flatMap { [$0.label, $0.value] } + chart.days.map(\.tooltip)
                + [WidgetContent(status: s, chart: chart).caption]
            for w in words {
                for bad in ["$", "onth", "orkday", "budget:", "pend"] { XCTAssertFalse(w.contains(bad), "\(bad) in \(w)") }
            }
        }
        for a in [AlertText.over(spent: 15, allowance: 14, futureShare: 13, weekly: true), .low(share: 6, originalShare: 14, weekly: true),
                  .used(0.8, spent: 12, left: 2, allowance: 14, weekly: true), .used(1, spent: 14, left: 0, allowance: 14, weekly: true),
                  .ahead(workdays: 1.2, weekly: true)] {
            for bad in ["$", "onth", "orkday", "budget"] { XCTAssertFalse((a.title + a.body).contains(bad), "\(bad) in \(a.title) \(a.body)") }
        }
    }

    func testStatusTextHasNoLoggedDollars() {
        var s = status(23.9, at(19, 12, 30), past)
        s.logged = Status.LoggedInfo(since: "2026-12-17", monthDollars: 221, todayDollars: 108, scannedAt: at(19, 12), unpricedModels: nil)
        XCTAssertNil(s.loggedLine)
        s.plan = nil
        XCTAssertNotNil(s.loggedLine)
    }

    func testWidget() {
        let s = status(23.9, at(19, 12, 30), past)
        let c = WidgetContent(status: s, chart: ChartModel.build(plan: s.plan!, series: []))
        XCTAssertEqual(c.amountAndRest.amount, "55%")
        XCTAssertEqual(c.amountAndRest.rest, "of today left")
        XCTAssertEqual(c.caption, "Day 3 of 8 \u{2022} 24% of week used")
        XCTAssertEqual(c.days.map(\.label), ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed", "Thu"])
    }

    /// Every "today" percentage is a share of today's budget; the week's share says so.
    func testOverTodaysBudget() {
        let s = status(17.5 + 19, at(19, 12, 30), past)
        XCTAssertEqual(s.display.headline, "0% of today left")
        XCTAssertEqual(s.display.todayLabel, "Today 133% used")
        XCTAssertFalse(s.display.paceLines[0].contains("%"), s.display.paceLines[0])
        XCTAssertEqual(s.menuText, "0%")
    }

    func testDayOffSaysShareOfTheWeek() {
        var set = settings
        set.weeklyRegularDaysOff = [1, 7]
        let s = status(18.5, at(19, 12, 30), past, settings: set)
        XCTAssertEqual(s.display.headline, "20% on Mon Dec 21")
        XCTAssertEqual(s.display.paceLines, ["of your week \u{2022} on pace"])
        XCTAssertEqual(s.display.todayLabel, "Mon Dec 21 \u{2022} 20% of your week planned")
        XCTAssertTrue(s.line.contains("next day Mon Dec 21 (20% of your week)"), s.line)
        XCTAssertEqual(s.menuText, "\u{2013}")
    }

    func testAutoRepacedWords() {
        var set = settings
        set.autoRepace = true
        // A quiet Friday: 6.4% instead of 14.3%, so Saturday's budget is 90.4 / 5.78 days = 15.6%.
        let quiet = [entry(0, at(17, 15, 2)), entry(3.2, at(17, 23, 58)), entry(3.2, at(18, 0, 5)), entry(9.6, at(18, 23, 58)), entry(9.6, at(19, 0, 5))]
        let s = status(16.6, at(19, 12, 30), quiet, settings: set)
        XCTAssertEqual(s.display.headline, "55% of today left")
        // 7 of 16 fills 4 cells with the pace mark at 5, so the words say behind, as the row does.
        XCTAssertEqual(s.display.paceLines, ["9% of your week \u{2022} 0.1 days behind pace"])
        XCTAssertEqual(s.display.noteLines, ["Today is 16% of your week \u{2022} plan was 14%"])
        let behind = status(10.6, at(19, 16), quiet, settings: set)
        XCTAssertEqual(behind.display.paceLines, ["15% of your week \u{2022} 0.8 days behind pace"])
        let over = status(9.6 + 20, at(19, 12, 30), quiet, settings: set)
        XCTAssertEqual(over.display.headline, "0% of today left")
        XCTAssertEqual(over.display.paceLines, ["over by 4% of your week"])
        XCTAssertEqual(over.display.noteLines, ["From tomorrow, 15% of your week \u{2022} plan was 14%"])
    }

    func testHoverAndAlertsSayWhatTheyAreAShareOf() {
        let s = status(23.9, at(19, 12, 30), past)
        let now = at(19, 12, 30)
        let series = DailySeries.build(reading: reading(23.9, now), history: past, local: nil, calendar: settings.calendar(now: now), now: now)
        let tips = ChartModel.build(plan: s.plan!, series: series).days.map(\.tooltip)
        XCTAssertEqual(tips[1], "Fri Dec 18 \u{2022} 14% of your week")
        XCTAssertEqual(tips[2], "Sat Dec 19 \u{2022} 45% of today used")
        XCTAssertEqual(tips[3], "Sun Dec 20 \u{2022} 14% of your week planned")
        XCTAssertEqual(AlertText.used(0.8, spent: 11, left: 3, allowance: 14, weekly: true, todayUsed: 80).body, "20% of today left, 3% of your week.")
        XCTAssertEqual(AlertText.used(1, spent: 15, left: -1, allowance: 14, weekly: true, todayUsed: 104).body,
                       "Today is 104% used. More today comes off the end of the week.")
    }

    func testTokens() {
        XCTAssertEqual(Tokens.short(2_100_000), "2.1M")
        XCTAssertEqual(Tokens.short(500_000_000), "500M")
        XCTAssertEqual(Tokens.short(1_240_000_000), "1.2B")
        XCTAssertEqual(Tokens.row(478_000_000), "478.0M")
    }

    // MARK: The engine

    func testEngineKeepsThePlanWithTheReading() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-week-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let e = Engine(paths: Paths(root: home))
        e.record(.success(reading(13, Date())))
        XCTAssertEqual(e.history().last?.plan, .weekly)
        XCTAssertTrue(e.settingsStore.load().onWeeklyPlan)
        XCTAssertTrue(e.localScanWindow().weekly)
        // The account can leave the reset out until the new week is first used.
        var r = reading(0, Date())
        r.resetsAt = nil
        e.record(.success(r))
        XCTAssertNotNil(e.readingFile().reading?.resetsAt)
        e.record(.success(Reading(takenAt: Date(), usedDollars: 5, limitDollars: 1250, source: "oauth")))
        XCTAssertFalse(e.settingsStore.load().onWeeklyPlan)
        XCTAssertNil(e.history().last?.plan)
    }
}
