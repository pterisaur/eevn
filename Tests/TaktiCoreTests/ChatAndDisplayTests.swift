import XCTest
@testable import TaktiCore
import PaceCore

/// Chat lines against the design reference (bp.py), and the popover's words for the comp states.
final class ChatAndDisplayTests: XCTestCase {
    static let jan1 = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!
    static let dec = WorkCalendar(daysOff: []).cycleWorkdays(resetsAt: jan1)!
    static let share = 1250.0 / 23
    static let farH = [1.04, 1.62, 1.24, 1.43, 1.14, 0.95, 1.89, 1.33, 1.53, 1.24, 1.43, 1.53]
    // Thu Dec 17 2026, 12:30 PM Denver: workday 13 of 23.
    static let now = ISO8601DateFormatter().date(from: "2026-12-17T19:30:00Z")!

    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func plan(before: Double, spent: Double) -> PlanResult {
        Plan.compute(PlanInputs(cap: 1250, workdays: Self.dec, today: Self.dec[12], dayFraction: 0.5,
                                spendBeforeToday: before, spendNow: before + spent))
    }

    func words(_ p: PlanResult) -> Words { Words(plan: p, calendar: WorkCalendar(daysOff: []), resetsAt: Self.jan1, now: Self.now) }

    /// bp.py's four states as plans: (plan, past-day spends).
    func bpState(_ name: String) -> (PlanResult, [Double]) {
        let planY = 12 * Self.share
        switch name {
        case "behind": return (plan(before: 599, spent: 10), [])
        case "on": return (plan(before: planY, spent: 27), [])
        case "mostly": return (plan(before: planY, spent: 25), [])
        default: return (plan(before: 900, spent: 111), Self.farH.map { $0 * Self.share })
        }
    }

    func testChatLinesMatchTheReferenceScript() {
        for name in ["behind", "on", "mostly", "far"] {
            let (p, past) = bpState(name)
            let c = ChatLine.build(plan: p, words: words(p), pastSpends: past, stale: false, ageMinutes: 1)
            XCTAssertEqual(ChatLine.oneLine(text: c.text, row: c.row), BPGolden.output["\(name)/emoji"], name)
        }
    }

    func testOneLineAndTheme() {
        XCTAssertEqual(ChatLine.oneLine(text: "\u{1F534} Claude budget: monthly cap used up, $40 over", row: nil),
                       "\u{1F534} Claude budget: monthly cap used up, $40 over")
        XCTAssertEqual(ChatLine.oneLine(text: "\u{1F7E3} Claude budget: $86 of $131  \u{2022}  on pace", row: "Today  ab|cd"),
                       "\u{1F7E3} Claude budget:\u{A0}\u{A0}Today\u{A0}\u{A0}ab|cd\u{A0}\u{A0}$86 of $131\u{A0}\u{A0}\u{2022}\u{A0}\u{A0}on pace")
        XCTAssertEqual(StatusLineTheme.isLight(colorfgbg: "0;15"), true)
        XCTAssertEqual(StatusLineTheme.isLight(colorfgbg: "0;default;7"), true)
        XCTAssertEqual(StatusLineTheme.isLight(colorfgbg: "15;0"), false)
        XCTAssertNil(StatusLineTheme.isLight(colorfgbg: nil))
        XCTAssertNil(StatusLineTheme.isLight(colorfgbg: "x"))
    }

    func testStatusLinesMatchTheReferenceScript() {
        for name in ["behind", "on", "mostly", "far"] {
            let (p, past) = bpState(name)
            let c = ChatLine.build(plan: p, words: words(p), pastSpends: past, stale: false, ageMinutes: 1)
            for (mode, dark) in [("ansi-light", false), ("ansi-dark", true)] {
                let got = ChatLine.statusLine(text: c.text, plan: p, pastSpends: past, dark: dark)
                XCTAssertEqual(got, BPGolden.output["\(name)/\(mode)"], "\(name) \(mode)")
            }
        }
    }

    func assertSameWithin1(_ a: String, _ b: String, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
        func split(_ s: String) -> (String, [Int]) {
            var skeleton = "", nums: [Int] = [], cur = ""
            for ch in s {
                if ch.isASCII && ch.isNumber { cur.append(ch); continue }
                if !cur.isEmpty { nums.append(Int(cur)!); skeleton += "#"; cur = "" }
                skeleton.append(ch)
            }
            if !cur.isEmpty { nums.append(Int(cur)!); skeleton += "#" }
            return (skeleton, nums)
        }
        let (sa, na) = split(a), (sb, nb) = split(b)
        XCTAssertEqual(sa, sb, msg, file: file, line: line)
        XCTAssertEqual(na.count, nb.count, msg, file: file, line: line)
        let off = zip(na, nb).filter { abs($0 - $1) > 1 }
        XCTAssertTrue(off.isEmpty, "\(msg): \(off)", file: file, line: line)
    }

    func testMonthRowIsCompressedToTenCells() {
        // 23 workdays: 13 so far, 10 ahead (5 of them used up).
        let b = ChatLine.monthBuckets(done: (1...13).map(Double.init), future: Array(repeating: false, count: 5) + Array(repeating: true, count: 5))
        XCTAssertEqual(b.done.count + b.future.count, 10)
        XCTAssertEqual(b.done.count, 6)
        XCTAssertEqual(b.done.first, 2)   // days 1 to 3 averaged
        XCTAssertEqual(b.future, [false, false, true, true])
        XCTAssertEqual(ChatLine.runs(13, 6), [3, 2, 2, 2, 2, 2])
        // A short month is shown day by day.
        let s = ChatLine.monthBuckets(done: [1, 2], future: [false])
        XCTAssertEqual(s.done, [1, 2])
        XCTAssertEqual(s.future, [false])
        // The last day of the cycle: no days ahead.
        XCTAssertEqual(ChatLine.monthBuckets(done: Array(repeating: 1, count: 22), future: []).done.count, 10)
    }

    func testThousandsOnlyWhenTooWide() {
        XCTAssertEqual(ChatLine.kilo(1011), "$1.0k")
        // Exact halves round up.
        XCTAssertEqual(ChatLine.kilo(1050), "$1.1k")
        XCTAssertEqual(ChatLine.kilo(1250), "$1.3k")
        XCTAssertEqual(ChatLine.kilo(1950), "$2.0k")
        XCTAssertEqual(ChatLine.kilo(1049), "$1.0k")
        // From $9,950 whole thousands.
        XCTAssertEqual(ChatLine.kilo(9949), "$9.9k")
        XCTAssertEqual(ChatLine.kilo(9950), "$10k")
        XCTAssertEqual(ChatLine.kilo(12_400), "$12k")
        XCTAssertEqual(ChatLine.kilo(12_500), "$13k")
        let (on, _) = bpState("on")
        let c = ChatLine.build(plan: on, words: words(on), pastSpends: [], stale: false, ageMinutes: 1)
        XCTAssertTrue(c.text.contains("$27 of $54"))
        XCTAssertLessThanOrEqual(ChatLine.columns(ChatLine.oneLine(text: c.text, row: c.row)), ChatLine.widthTarget)
    }

    func testChatRowRules() {
        let (on, _) = bpState("on")
        let row = ChatLine.build(plan: on, words: words(on), pastSpends: [], stale: false, ageMinutes: 1).row!
        // 10 cells plus the "|" pace mark, no spaces; the mark does not replace a cell.
        let cells = Array(row.dropFirst("Today  ".count))
        XCTAssertEqual(cells.count, 11)
        XCTAssertEqual(cells.filter { $0 == "|" }.count, 1)
        XCTAssertFalse(row.dropFirst("Today  ".count).contains(" "))
        XCTAssertFalse(row.contains("\u{1F525}"))
        // Month view only once today is past its allowance.
        XCTAssertFalse(ChatLine.monthView(on))
        XCTAssertTrue(ChatLine.monthView(bpState("far").0))
        XCTAssertEqual(ChatLine.monthCell(ratio: 0.74), "\u{1F7E6}")
        XCTAssertEqual(ChatLine.monthCell(ratio: 1.25), "\u{1F7E6}")
        XCTAssertEqual(ChatLine.monthCell(ratio: 1.49), "\u{1F7E6}")
        XCTAssertEqual(ChatLine.monthCell(ratio: 1.5), "\u{1F7E5}")
        // Month row: at most 10 cells plus the pace mark, every cell two columns wide; used-up
        // days are the hollow square (never filled), padded to the emoji width.
        let (far, _) = bpState("far")
        let month = ChatLine.build(plan: far, words: words(far), pastSpends: [], stale: false, ageMinutes: 1).row!
        let body = String(month.dropFirst("Month  ".count)).replacingOccurrences(of: ChatLine.usedUp, with: "U")
        let mcells = Array(body).map(String.init).filter { $0 != "|" }.map { $0 == "U" ? ChatLine.usedUp : $0 }
        XCTAssertLessThanOrEqual(mcells.count, ChatLine.monthCells)
        XCTAssertTrue(mcells.contains(ChatLine.usedUp))
        XCTAssertFalse(month.contains("\u{25AB}") || month.contains("\u{1F533}"))
        for c in mcells { XCTAssertEqual(ChatLine.columns(c), 2, c) }
        XCTAssertEqual(ChatLine.terminalForm(ChatLine.usedUp), "\u{25A2} ")
    }

    func testPaceColorsAreTheOwnersDefaultFills() {
        XCTAssertEqual(Palette.pace(.behind, dark: false).hex, "#337DFD")
        XCTAssertEqual(Palette.pace(.onPace, dark: false).hex, "#AC51FB")
        XCTAssertEqual(Palette.pace(.farAhead, dark: false).hex, "#C2184A")
        XCTAssertEqual(Palette.pace(.behind, dark: true).hex, "#54A2FF")
        XCTAssertEqual(Palette.pace(.onPace, dark: true).hex, "#C280FF")
        XCTAssertEqual(Palette.pace(.farAhead, dark: true).hex, "#FF5C7C")
        XCTAssertEqual(Palette.unspent(dark: false).hex, "#DCDDE2")
        XCTAssertEqual(Palette.unspent(dark: true).hex, "#3C3E46")
        // A bar on the even-share line is neutral; a 17.5 pt day just under it blends toward blue.
        XCTAssertEqual(Palette.bar(height: 19.2, line: 19.2, dark: false).hex, "#AC51FB")
        XCTAssertEqual(Palette.bar(height: 48, line: 19.2, dark: false).hex, "#C2184A")
        XCTAssertEqual(Palette.bar(height: 2, line: 19.2, dark: false).hex, "#337DFD")
        XCTAssertEqual(Palette.bar(height: 17.5, line: 19.2, dark: false), Palette.mix(Palette.ends(dark: false).neutral, Palette.ends(dark: false).blue, 1.7 / 17.2))
        let darkEnds = Palette.ends(dark: true)
        XCTAssertEqual(Palette.bar(height: 26.6, line: 19.2, dark: true),
                       Palette.mix(darkEnds.neutral, darkEnds.crimson, 7.4 / 9.6))
    }

    /// 50% or more over the share is full crimson; between 1x and 1.5x it blends; the blue side is unchanged.
    func testFullCrimsonAtOneAndAHalfTimesTheShare() {
        for dark in [false, true] {
            let e = Palette.ends(dark: dark)
            XCTAssertEqual(Palette.bar(height: 19.2 * 1.5, line: 19.2, dark: dark), e.crimson)
            XCTAssertEqual(Palette.bar(height: 19.2 * 2, line: 19.2, dark: dark), e.crimson)
            XCTAssertEqual(Palette.bar(height: 48, line: 19.2, dark: dark), e.crimson)
            XCTAssertEqual(Palette.bar(height: 19.2 * 1.25, line: 19.2, dark: dark), Palette.mix(e.neutral, e.crimson, 0.5))
            XCTAssertEqual(Palette.bar(height: 19.2, line: 19.2, dark: dark), e.neutral)
            XCTAssertEqual(Palette.bar(height: 2, line: 19.2, dark: dark), e.blue)
            XCTAssertEqual(Palette.bar(height: 10.6, line: 19.2, dark: dark), Palette.mix(e.neutral, e.blue, 0.5))
        }
        XCTAssertEqual(Palette.bar(height: 48, line: 19.2, dark: false).hex, "#C2184A")
        XCTAssertEqual(Palette.bar(height: 48, line: 19.2, dark: true).hex, "#FF5C7C")
    }

    /// Bar contrast against the unspent gray, measured and recorded, not tuned: the fills are the
    /// owner's approved picks (2026-12-16), so a value under 3:1 is her choice.
    func testEveryBarColorContrastsWithUnspent() {
        func lum(_ c: RGB) -> Double {
            func ch(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b)
        }
        func ratio(_ a: RGB, _ b: RGB) -> Double { let (x, y) = (lum(a), lum(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for dark in [false, true] {
            let bg = Palette.unspent(dark: dark)
            let all = stride(from: 2.0, through: 48.0, by: 0.1).map { ($0, ratio(Palette.bar(height: $0, line: 19.2, dark: dark), bg)) }
            let worst = all.min { $0.1 < $1.1 }!
            print("contrast \(dark ? "dark" : "light"): worst \(String(format: "%.3f", worst.1)) at \(String(format: "%.1f", worst.0)) pt, \(Palette.bar(height: worst.0, line: 19.2, dark: dark).hex)")
            // Measured 2026-12-16 with the owner's fills: 2.81 light (the blue end), 3.59 dark (full red).
            XCTAssertGreaterThanOrEqual(worst.1, dark ? 3.55 : 2.8, dark ? "dark" : "light")
        }
    }

    // MARK: Popover words for the comp states

    /// Ahead by more workdays than the month has left reads as the workdays left, always a count.
    func testNeverMoreWorkdaysAheadThanLeft() {
        let p = plan(before: 1180, spent: 140)
        XCTAssertGreaterThan(p.workdaysDelta, p.workdaysLeft)
        XCTAssertEqual(words(p).stateWords, "\(Rounded.workdaysLeft(p.workdaysLeft)) workdays ahead of pace")
    }

    /// The Details chart's rest of the month: every day after today through Dec 31, the future
    /// workdays with their budgets, weekends as days off.
    func testMonthRestRunsToTheMonthEnd() {
        let p = plan(before: 12 * Self.share, spent: 27)
        let rest = MonthRest.days(plan: p)
        XCTAssertEqual(rest.first?.date, "2026-12-18")
        XCTAssertEqual(rest.last?.date, "2026-12-31")
        XCTAssertEqual(rest.count, 14)
        XCTAssertEqual(rest.filter(\.isWorkday).map(\.date), p.futureWorkdays)
        XCTAssertEqual(rest.filter(\.isWorkday).map(\.budget), p.futureBudgets)
        XCTAssertFalse(rest.first { $0.date == "2026-12-19" }!.isWorkday)
    }

    /// Chat keeps two spaces around the bullet; monospaced output (terminal, CLI) gets one.
    func testMonospacedOutputSinglesTheBulletSpacing() {
        let chat = "\u{1F7E3} Claude budget: $9 of $66  \u{2022}  on pace  \u{2022}  reading 3 hr old"
        XCTAssertEqual(ChatLine.monospaced(chat), "\u{1F7E3} Claude budget: $9 of $66 \u{2022} on pace \u{2022} reading 3 hr old")
        XCTAssertEqual(ChatLine.terminalForm(chat), ChatLine.monospaced(chat))
    }

    /// The even-share line comes in front of the bars only when every bar sits on it.
    func testEvenShareLineInFrontOnlyWhenEveryBarSitsOnIt() {
        func day(_ id: String, _ kind: ChartDay.Kind, _ h: Double) -> ChartDay {
            ChartDay(date: id, kind: kind, height: h, shareHeight: h, fillHeight: h, colorHeight: h, dollars: 0,
                     estimated: false, noReading: false, empty: false, tooltip: "")
        }
        let onLine = [day("a", .past, 19.2), day("b", .past, 19.4), day("c", .today, 19.2), day("d", .future, 19.2)]
        XCTAssertTrue(ChartModel(days: onLine, scale: 100, lineHeight: 19.2).lineInFront)
        let mixed = [day("a", .past, 19.2), day("b", .past, 30), day("c", .today, 8)]
        XCTAssertFalse(ChartModel(days: mixed, scale: 100, lineHeight: 19.2).lineInFront)
        // A new month: no past bars, today and the future at the share.
        let newMonth = [day("c", .today, 19.2), day("d", .future, 19.2)]
        XCTAssertTrue(ChartModel(days: newMonth, scale: 100, lineHeight: 19.2).lineInFront)
        // A carryover makes today's column taller than the share.
        let carry = [day("a", .past, 19.2), day("c", .today, 30), day("d", .future, 19.2)]
        XCTAssertFalse(ChartModel(days: carry, scale: 100, lineHeight: 19.2).lineInFront)
    }

    func testDisplayWordsForTheCompStates() {
        let behind = words(plan(before: 599, spent: 10)).display(stale: false, reading: reading(609), failedSince: false, baseline: nil)
        XCTAssertEqual(behind.headline, "$97 left today")
        XCTAssertEqual(behind.paceLines, ["of $107 \u{2022} 1.0 workdays behind pace"])
        XCTAssertEqual(behind.todayLabel, "Today $10 of $107 \u{2022} incl. $53 carried over")
        XCTAssertEqual(behind.caption, "Workday 13 of 23 \u{2022} height is each day\u{2019}s spend")
        XCTAssertEqual(behind.workdaysLeft, "10.5")
        XCTAssertEqual(behind.resets, "Dec 31 at 5 PM")
        XCTAssertEqual(behind.capUsed, "$609 of $1,250 \u{2022} 49%")

        let on = words(plan(before: 12 * Self.share, spent: 27)).display(stale: false, reading: reading(679), failedSince: false, baseline: nil)
        XCTAssertEqual(on.headline, "$27 left today")
        XCTAssertEqual(on.paceLines, ["of $54 \u{2022} on pace"])
        XCTAssertEqual(on.todayLabel, "Today $27 of $54")
        XCTAssertEqual(on.paceTimeLabel, "12:30")

        let ahead = words(plan(before: 685, spent: 49)).display(stale: false, reading: reading(734), failedSince: false, baseline: nil)
        XCTAssertEqual(ahead.headline, "$5 left today")
        XCTAssertEqual(ahead.paceLines, ["of $54 \u{2022} 0.6 workdays ahead of pace"])

        let far = words(plan(before: 900, spent: 111)).display(stale: false, reading: reading(1011), failedSince: false, baseline: nil)
        XCTAssertEqual(far.headline, "$0 left today")
        XCTAssertEqual(far.paceLines, ["of $54 \u{2022} 5.6 workdays ahead of pace"])
        XCTAssertEqual(far.todayLabel, "Today $111 of $54")
    }

    func testAutoRepaceWords() {
        func auto(_ before: Double, _ spent: Double) -> Display {
            let p = Plan.compute(PlanInputs(cap: 1250, workdays: Self.dec, today: Self.dec[12], dayFraction: 0.5,
                                            spendBeforeToday: before, spendNow: before + spent, autoRepace: true))
            return words(p).display(stale: false, reading: reading(before + spent), failedSince: false, baseline: nil)
        }
        let behind = auto(599, 10)
        XCTAssertEqual(behind.headline, "$49 left today")
        XCTAssertEqual(behind.paceLines, ["of $59 \u{2022} $20 behind pace"])
        XCTAssertEqual(behind.noteLines, ["plan was $54"])
        XCTAssertEqual(behind.caption, "Workday 13 of 23 \u{2022} auto re-paced 5 PM yesterday")
        XCTAssertEqual(behind.todayLabel, "Today $10 of $59")
        let ahead = auto(685, 49)
        XCTAssertEqual(ahead.paceLines, ["of $51 \u{2022} $23 ahead of pace"])
        XCTAssertEqual(ahead.noteLines, ["plan was $54"])
        // $5 of $9 is a cell past the mark ($5) but no dollars ahead: the words alone.
        XCTAssertEqual(auto(1150, 5).paceLines, ["of $9 \u{2022} ahead of pace"])
        let over = auto(900, 111)
        XCTAssertEqual(over.headline, "$0 left today")
        XCTAssertEqual(over.paceLines, ["of $32 \u{2022} $79 over"])
        XCTAssertEqual(over.noteLines, ["$24 a day from tomorrow \u{2022} plan was $54"])
        XCTAssertEqual(over.caption, "Workday 13 of 23 \u{2022} auto re-paced, today went over")
    }

    func reading(_ used: Double) -> Reading {
        Reading(takenAt: Self.now.addingTimeInterval(-120), usedDollars: used, limitDollars: 1250, source: "oauth")
    }

    // MARK: Chart model

    func testChartModelFarAhead() {
        let p = plan(before: 900, spent: 111)
        let series = zip(Self.dec.prefix(12), Self.farH).map {
            DayPoint(date: $0.0, dollars: $0.1 * Self.share, allowance: nil, isWorkday: true, estimated: false, isToday: false)
        }
        let m = ChartModel.build(plan: p, series: series)
        XCTAssertEqual(m.days.count, 23)
        // Today's $111 is above 2x the share, so it sets the top and pushes the line below 26 pt.
        XCTAssertEqual(m.scale, 111, accuracy: 1e-9)
        XCTAssertEqual(m.lineHeight, Self.share / 111 * 52, accuracy: 1e-9)
        XCTAssertLessThan(m.lineHeight, 26)
        XCTAssertEqual(m.days.filter(\.empty).count, 5)
        XCTAssertEqual(m.days.filter { $0.kind == .future && $0.height == 1 }.count, 5)
        let today = m.days[12]
        XCTAssertEqual(today.kind, .today)
        XCTAssertEqual(today.height, 52, accuracy: 1e-9)
        XCTAssertEqual(today.fillHeight, today.height, accuracy: 1e-9)
        XCTAssertEqual(m.days[17].tooltip, "Thu Dec 24 \u{2022} $22 of $54 left")
        XCTAssertEqual(m.days[22].tooltip, "Thu Dec 31 \u{2022} no budget left")
        XCTAssertEqual(m.days[13].tooltip, "Fri Dec 18 \u{2022} $54 plan")
    }

    /// Today at 2.85x the share (behind, with carryover): the whole column fits at 48 pt, nothing
    /// exceeds the top, and the share line and past bars scale down with it.
    func testTallTodayFitsTheChart() {
        let before = 12 * Self.share - 1.85 * Self.share
        let p = plan(before: before, spent: 20)
        let series = zip(Self.dec.prefix(12), Self.farH).map {
            DayPoint(date: $0.0, dollars: $0.1 * Self.share, allowance: nil, isWorkday: true, estimated: false, isToday: false)
        }
        let m = ChartModel.build(plan: p, series: series)
        let today = m.days[12]
        XCTAssertEqual(p.allowance! / p.share, 2.85, accuracy: 0.01)
        XCTAssertEqual(m.scale, p.allowance!, accuracy: 1e-9)
        XCTAssertEqual(today.height, 52, accuracy: 1e-9)
        XCTAssertTrue(m.days.allSatisfy { $0.height <= 52 + 1e-9 }, "nothing is clipped")
        XCTAssertEqual(m.lineHeight, 52 / 2.85, accuracy: 0.2)   // about 18.2 pt, down from 26
        XCTAssertEqual(today.shareHeight, m.lineHeight, accuracy: 1e-9)
        // Overspent past the allowance: the spend sets the top.
        let over = ChartModel.build(plan: plan(before: before, spent: 200), series: series)
        XCTAssertEqual(over.days[12].height, 52, accuracy: 1e-9)
        XCTAssertEqual(over.scale, 200, accuracy: 1e-9)
    }

    func testArrowKeysMoveBetweenDaysAndStopAtTheEnds() {
        let m = ChartModel.build(plan: plan(before: 652, spent: 27), series: [])
        XCTAssertEqual(m.step(from: nil, by: 1), 13)   // starts from today (index 12)
        XCTAssertEqual(m.step(from: nil, by: -1), 11)
        XCTAssertEqual(m.step(from: 0, by: -1), 0)
        XCTAssertEqual(m.step(from: 22, by: 1), 22)
        XCTAssertEqual(m.step(from: 5, by: 1), 6)
        XCTAssertNil(ChartModel(days: [], scale: 1, lineHeight: 1).step(from: nil, by: 1))
    }

    func testEveryBarHasASpokenLabel() {
        let p = plan(before: 900, spent: 111)
        let series = zip(Self.dec.prefix(12), Self.farH).map {
            DayPoint(date: $0.0, dollars: $0.1 * Self.share, allowance: nil, isWorkday: true, estimated: $0.0 < "2026-12-11", isToday: false)
        }
        let m = ChartModel.build(plan: p, series: series)
        let labels = m.days.indices.map(m.accessibilityLabel)
        XCTAssertEqual(labels.count, 23)
        XCTAssertTrue(labels.allSatisfy { $0.count > 10 })
        XCTAssertEqual(labels[0], "Tue Dec 1 \u{2022} $57 (est.) \u{2022} 5% of cap")
        XCTAssertEqual(labels[12], "Thu Dec 17 \u{2022} $111 of $54 so far, today")
        XCTAssertEqual(labels[22], "Thu Dec 31 \u{2022} no budget left")
        // Each label starts with its own date, so VoiceOver reads which day it is.
        for (d, l) in zip(m.days, labels) { XCTAssertTrue(l.hasPrefix(Fmt.day(d.date)), l) }
    }

    func testChartTodayWhenBehindShowsCarryover() {
        let p = plan(before: 599, spent: 10)
        let m = ChartModel.build(plan: p, series: [])
        let today = m.days.first { $0.kind == .today }!
        XCTAssertEqual(today.tooltip, "Thu Dec 17 \u{2022} $54 + $53 carried over")
        XCTAssertEqual(today.shareHeight, 26, accuracy: 1e-9)
        XCTAssertGreaterThan(today.height, today.shareHeight)
        XCTAssertEqual(m.days.filter { $0.noReading }.count, 12)
        XCTAssertTrue(m.days[0].tooltip.hasSuffix("no reading"))
    }

    func testChartPastHeightsStayFixedAcrossARepace() {
        let series = zip(Self.dec.prefix(12), [30.0, 41, 25, 38, 44, 29, 35, 40, 33, 39, 47, 49]).map {
            DayPoint(date: $0.0, dollars: $0.1, allowance: nil, isWorkday: true, estimated: false, isToday: false)
        }
        func repaced(_ before: Double) -> PlanResult {
            let b = Baseline(date: Self.dec[12], spendBefore: before, resetsAt: Self.jan1, setAt: Self.now)
            return Plan.compute(PlanInputs(cap: 1250, workdays: Self.dec, today: Self.dec[12], dayFraction: 0.5,
                                           spendBeforeToday: before, spendNow: before + 10, baseline: b))
        }
        // A small carryover stays under the usual top, so a re-pace leaves past heights alone.
        let small1 = ChartModel.build(plan: plan(before: 600, spent: 10), series: series)
        let small2 = ChartModel.build(plan: repaced(600), series: series)
        XCTAssertEqual(small1.scale, small2.scale)
        XCTAssertEqual(small1.days.prefix(12).map(\.height), small2.days.prefix(12).map(\.height))

        // A carryover that sets the top ($202 on a $54 share): the re-pace removes it, so the
        // chart scales back up to the usual 2x share and past bars grow with it.
        let before = plan(before: 450, spent: 10)
        let after = repaced(450)
        let m1 = ChartModel.build(plan: before, series: series)
        let m2 = ChartModel.build(plan: after, series: series)
        XCTAssertEqual(m1.scale, before.allowance!, accuracy: 1e-9)
        XCTAssertEqual(m2.scale, 2 * Self.share, accuracy: 1e-9)
        XCTAssertEqual(m1.days[12].height, 52, accuracy: 1e-9)
        // The even-share line stays on the original share; the re-paced future bars sit above it.
        XCTAssertEqual(m2.lineHeight, 26, accuracy: 1e-9)
        XCTAssertEqual(m2.days.last!.height, (800.0 / 11) / m2.scale * 52, accuracy: 1e-9)
    }

    /// Only recalculating the plan itself (a change of workdays) moves the line, never a re-pace.
    /// A re-pace keeps the line's dollars and every past bar's color; a day off moves the line.
    func testRepaceNeverMovesTheLineOrRecolorsBars() {
        let series = zip(Self.dec.prefix(12), [30.0, 41, 25, 38, 44, 29, 35, 40, 33, 3, 47, 120]).map {
            DayPoint(date: $0.0, dollars: $0.1, allowance: nil, isWorkday: true, estimated: false, isToday: false)
        }
        let b = Baseline(date: Self.dec[12], spendBefore: 450, resetsAt: Self.jan1, setAt: Self.now)
        for (before, after) in [(plan(before: 450, spent: 10), Plan.compute(PlanInputs(
            cap: 1250, workdays: Self.dec, today: Self.dec[12], dayFraction: 0.5,
            spendBeforeToday: 450, spendNow: 460, baseline: b))), (plan(before: 600, spent: 10), Plan.compute(PlanInputs(
            cap: 1250, workdays: Self.dec, today: Self.dec[12], dayFraction: 0.5, spendBeforeToday: 600, spendNow: 610,
            baseline: Baseline(date: Self.dec[12], spendBefore: 600, resetsAt: Self.jan1, setAt: Self.now))))] {
            XCTAssertNotEqual(before.share, after.share, accuracy: 0.01)
            XCTAssertEqual(before.originalShare, after.originalShare)
            let m1 = ChartModel.build(plan: before, series: series)
            let m2 = ChartModel.build(plan: after, series: series)
            // The line's dollar value is the same before and after.
            XCTAssertEqual(m1.lineHeight / 52 * m1.scale, m2.lineHeight / 52 * m2.scale, accuracy: 1e-9)
            XCTAssertEqual(m2.lineHeight / 52 * m2.scale, Self.share, accuracy: 1e-9)
            // Past bars and today keep their colors, light and dark.
            for dark in [false, true] {
                let c1 = m1.days.filter { $0.kind != .future }.map { Palette.bar(height: $0.colorHeight, line: m1.colorLine, dark: dark) }
                let c2 = m2.days.filter { $0.kind != .future }.map { Palette.bar(height: $0.colorHeight, line: m2.colorLine, dark: dark) }
                XCTAssertEqual(c1, c2)
            }
        }
        // Adding a day off spreads the cap over fewer workdays, so the line moves up.
        let fewer = Array(Self.dec.dropLast())
        let off = Plan.compute(PlanInputs(cap: 1250, workdays: fewer, today: Self.dec[12], dayFraction: 0.5,
                                          spendBeforeToday: 600, spendNow: 610))
        let m3 = ChartModel.build(plan: off, series: series)
        XCTAssertEqual(off.originalShare, 1250.0 / Double(fewer.count), accuracy: 1e-9)
        XCTAssertEqual(m3.lineHeight / 52 * m3.scale, 1250.0 / Double(fewer.count), accuracy: 1e-9)
        XCTAssertGreaterThan(off.originalShare, Self.share)
    }
}

/// Engine-level: re-pace and Undo through the logged settings, month reset, data-folder migration.
final class EngineFlowTests: XCTestCase {
    var dir: URL!
    var engine: Engine!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("eevn-\(UUID().uuidString)")
        engine = Engine(paths: Paths(root: dir))
        try? engine.settingsStore.mutate(source: "test", change: "no imports") { $0.noWorkDaysFile = "" }
    }

    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func seed(before: Double, spent: Double) {
        engine.record(.success(Reading(takenAt: d("2026-12-17T06:59:00Z"), usedDollars: before, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-17T19:28:00Z"), usedDollars: before + spent, limitDollars: 1250, source: "oauth")))
    }

    func testAnOlderReadingNeverReplacesANewerOne() {
        seed(before: 560, spent: 27)
        let cached = Reading(takenAt: d("2026-12-16T22:00:00Z"), usedDollars: 500, limitDollars: 1250, source: "older")
        engine.record(.success(cached))
        XCTAssertEqual(engine.readingFile().reading?.usedDollars, 587)
        XCTAssertEqual(engine.readingFile().reading?.source, "oauth")
        let newer = Reading(takenAt: d("2026-12-17T19:29:00Z"), usedDollars: 590, limitDollars: 1250, source: "older")
        engine.record(.success(newer))
        XCTAssertEqual(engine.readingFile().reading?.source, "older")
    }

    func testRepaceAndUndoThroughTheEngine() throws {
        seed(before: 450, spent: 10)
        let now = d("2026-12-17T19:30:00Z")
        let s0 = engine.status(now: now, write: false)
        XCTAssertEqual(s0.display.headline, "$246 left today")
        try engine.repace(source: "app", now: now)
        XCTAssertTrue(engine.settingsStore.changes().last!.change.hasPrefix("re-paced 2026-12-17: +$19 a day ($54 to $73)"))
        let s1 = engine.status(now: now, write: false)
        XCTAssertEqual(s1.display.headline, "$63 left today")
        XCTAssertEqual(s1.display.paceLines, ["of $73 \u{2022} on pace"])
        XCTAssertEqual(s1.display.caption, "Workday 13 of 23 \u{2022} re-paced Dec 17")
        XCTAssertTrue(s1.display.captionUndo)
        // The tick still shows after a re-pace, so its time label does too.
        XCTAssertNotNil(s1.plan?.paceMarkDollars)
        XCTAssertEqual(s1.display.paceTimeLabel, "12:30")
        XCTAssertTrue(s1.line.hasPrefix("\u{1F7E3} Claude budget: $10 of $73  \u{2022}  on pace"))
        try engine.undoRepace(source: "app")
        let s2 = engine.status(now: now, write: false)
        XCTAssertEqual(s2.display.headline, "$246 left today")
        XCTAssertEqual(s2.plan?.mode, .even)
        XCTAssertThrowsError(try engine.undoRepace(source: "app"))
    }

    /// The even-share line stays at the original plan's share (cap / the month's workdays)
    /// through a re-pace, an undo and auto re-pace: the line is always drawn at that dollar
    /// amount on the chart's scale. (Its height in points follows the scale, which includes
    /// today's full column, so a large carryover today lowers it, as it lowers every bar.)
    func testRepaceNeverMovesTheEvenShareLine() throws {
        seed(before: 450, spent: 10)
        let now = d("2026-12-17T19:30:00Z")
        func lineDollars() -> Double {
            let s = engine.status(now: now, write: false)
            let c = ChartModel.build(plan: s.plan!, series: engine.series(now: now))
            return c.lineHeight / Heights.top * c.scale
        }
        let even = 1250.0 / 23
        XCTAssertEqual(lineDollars(), even, accuracy: 0.001)
        try engine.repace(source: "app", now: now)
        XCTAssertEqual(engine.status(now: now, write: false).plan!.share, 73, accuracy: 0.5)
        XCTAssertEqual(lineDollars(), even, accuracy: 0.001)
        try engine.undoRepace(source: "app")
        XCTAssertEqual(lineDollars(), even, accuracy: 0.001)
        try engine.settingsStore.mutate(source: "test", change: "auto on") { $0.autoRepace = true }
        XCTAssertNotEqual(engine.status(now: now, write: false).plan!.share, even, accuracy: 0.5)
        XCTAssertEqual(lineDollars(), even, accuracy: 0.001)
    }

    func testRepaceIsRefusedInAutoMode() throws {
        seed(before: 599, spent: 10)
        try engine.settingsStore.mutate(source: "test", change: "auto on") { $0.autoRepace = true }
        XCTAssertThrowsError(try engine.repace(source: "app", now: d("2026-12-17T19:30:00Z")))
    }

    func testMonthResetBeforeTheFirstWorkday() throws {
        try engine.settingsStore.mutate(source: "test", change: "days off") {
            $0.daysOff.add("2027-01-01")
            $0.daysOff.add("2027-01-18")
        }
        // Thu Dec 31, 7:30 PM Denver: the cap reset at 5 PM (midnight UTC).
        engine.record(.success(Reading(takenAt: d("2027-01-01T02:28:00Z"), usedDollars: 0, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2027-01-01T02:30:00Z"), write: false)
        XCTAssertEqual(s.state, "newMonth")
        XCTAssertEqual(s.display.headline, "$66 on Mon Jan 4")
        XCTAssertEqual(s.display.noteLines, ["New month started \u{2022} next workday Mon Jan 4"])
        XCTAssertEqual(s.display.caption, "19 workdays \u{2022} first is Mon Jan 4 \u{2022} height is each day\u{2019}s share")
        XCTAssertEqual(s.display.todayLabel, "Next workday Mon Jan 4 \u{2022} $0 of $66")
        XCTAssertEqual(s.display.resets, "Jan 31 at 5 PM")
        XCTAssertEqual(s.line, "\u{1F7E3} Claude budget: new month  \u{2022}  $0 of $1,250  \u{2022}  next workday Mon Jan 4 ($66)")
        XCTAssertNil(s.row)
        XCTAssertEqual(s.menuText, "$66")
    }

    func testMonthResetFirstWorkday() throws {
        try engine.settingsStore.mutate(source: "test", change: "days off") { $0.daysOff.add("2027-01-01"); $0.daysOff.add("2027-01-18") }
        engine.record(.success(Reading(takenAt: d("2027-01-04T06:59:00Z"), usedDollars: 0, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2027-01-04T16:14:00Z"), usedDollars: 9, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2027-01-04T16:15:00Z"), write: false)
        XCTAssertEqual(s.display.headline, "$57 left today")
        XCTAssertEqual(s.display.paceLines, ["of $66 \u{2022} on pace"])
        XCTAssertEqual(s.display.caption, "Workday 1 of 19 \u{2022} height is each day\u{2019}s spend")
        XCTAssertEqual(s.display.todayLabel, "Today $9 of $66")
        XCTAssertEqual(s.display.workdaysLeft, "18.9")
        XCTAssertEqual(s.line, "\u{1F7E3} Claude budget: $9 of $66  \u{2022}  on pace")
    }

    func testCapUsedUp() {
        engine.record(.success(Reading(takenAt: d("2026-12-17T06:59:00Z"), usedDollars: 1179, limitDollars: 1250, source: "oauth")))
        engine.record(.success(Reading(takenAt: d("2026-12-17T19:28:00Z"), usedDollars: 1290, limitDollars: 1250, source: "oauth")))
        let s = engine.status(now: d("2026-12-17T19:30:00Z"), write: false)
        XCTAssertEqual(s.state, "capUsedUp")
        XCTAssertEqual(s.display.headline, "$0 left this month")
        XCTAssertEqual(s.display.paceLines, ["\(s.display.workdaysLeft) workdays ahead of pace"])
        XCTAssertEqual(s.display.todayLabel, "Today \u{2022} monthly cap used up")
        XCTAssertEqual(s.line, "\u{1F534} Claude budget: monthly cap used up, $40 over  \u{2022}  resets Dec 31 at 5 PM")
        XCTAssertNil(s.row)
    }

    func testStaleNotice() {
        engine.record(.success(Reading(takenAt: d("2026-12-17T20:12:00Z"), usedDollars: 679, limitDollars: 1250, source: "oauth")),
                      now: d("2026-12-17T20:12:00Z"))
        let s = engine.status(now: d("2026-12-17T23:15:00Z"), write: false)
        XCTAssertTrue(s.stale)
        XCTAssertEqual(s.display.notice, "Last reading 3 hr ago, at 1:12 PM.")
    }

    func testDataFolderMovesFromLunteThenDagtis() throws {
        let fm = FileManager.default
        let support = dir.appendingPathComponent("support")
        try fm.createDirectory(at: support.appendingPathComponent("Dagtis"), withIntermediateDirectories: true)
        try fm.createDirectory(at: support.appendingPathComponent("Lunte"), withIntermediateDirectories: true)
        try "{}".write(to: support.appendingPathComponent("Lunte/settings.json"), atomically: true, encoding: .utf8)
        let root = support.appendingPathComponent("Eevn")
        XCTAssertEqual(Paths.migrate(support: support, to: root)?.lastPathComponent, "Lunte")
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("settings.json").path))
        XCTAssertFalse(fm.fileExists(atPath: support.appendingPathComponent("Lunte").path))
        // Once the folder exists, nothing else moves.
        XCTAssertNil(Paths.migrate(support: support, to: root))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("Dagtis").path))
        // Dagtis moves when it is the only one.
        let other = dir.appendingPathComponent("support2")
        try fm.createDirectory(at: other.appendingPathComponent("Dagtis"), withIntermediateDirectories: true)
        XCTAssertEqual(Paths.migrate(support: other, to: other.appendingPathComponent("Eevn"))?.lastPathComponent, "Dagtis")
    }

    func testHolidayCalendarDaysAreDaysOff() {
        engine.saveHolidayCache(HolidayCache(calendarID: "x", calendarTitle: "Holidays", days: ["2026-12-25": "Christmas"], at: Date()))
        XCTAssertTrue(engine.calendar().daysOff.contains("2026-12-25"))
        try? engine.settingsStore.mutate(source: "test", change: "none") { $0.holidayCalendarID = "none" }
        XCTAssertFalse(engine.calendar().daysOff.contains("2026-12-25"))
    }
}

extension ChatAndDisplayTests {
    /// Cap used shows the percent worked out from the rounded dollars it shows.
    func testCapUsedPercent() {
        XCTAssertEqual(Fmt.capUsed(used: 0, limit: 1250), "$0 of $1,250 \u{2022} 0%")
        XCTAssertEqual(Fmt.capUsed(used: 786.4, limit: 1250), "$786 of $1,250 \u{2022} 63%")
        XCTAssertEqual(Fmt.capUsed(used: 1249.6, limit: 1250), "$1,250 of $1,250 \u{2022} 100%")
        XCTAssertEqual(Fmt.capUsed(used: 1249, limit: 1250), "$1,249 of $1,250 \u{2022} 99%")
        XCTAssertEqual(Fmt.capUsed(used: 1300, limit: 1250), "$50 over \u{2022} 104%")
        XCTAssertEqual(Fmt.capUsed(used: 1251, limit: 1250), "$1 over \u{2022} 101%")
    }
}
