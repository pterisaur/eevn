import Foundation
import PaceCore

/// What one widget shows at one moment: the popover's words and the chart as fractions, so the
/// widget does no pace math of its own.
public struct WidgetContent: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        /// past, today or future.
        public var kind: String
        /// 0...1 of the chart's height; the tallest bar is 1.
        public var height: Double
        /// Today: the plan share (any carried-over part sits above it) and the spend so far.
        public var share: Double
        public var fill: Double
        /// The height the color is read from, on the fixed color scale.
        public var colorHeight: Double
        public var empty: Bool
        /// Weekly: the weekday under the bar, and a day before an early reset, drawn faded.
        public var label: String? = nil
        public var faded: Bool? = nil
    }

    public var headline: String
    public var paceLines: [String]
    public var noteLines: [String]
    public var caption: String
    /// The pace color: behind, onPace, ahead or farAhead.
    public var pace: PaceState
    /// The today bar: spend and the now tick as fractions of today's allowance.
    public var todayFill: Double
    public var tick: Double?
    public var tickLabel: String?
    public var days: [Day]
    /// The even-share line, as a fraction of the chart's height.
    public var line: Double
    public var lineInFront: Bool
    /// No reading yet: no today bar, gray stand-in bars.
    public var firstRun: Bool
    /// The reading is old: charts are dimmed, as in the popover.
    public var stale: Bool

    public init(status st: Status, chart: ChartModel?) {
        let d = st.display, p = st.plan
        headline = d.headline
        paceLines = d.paceLines
        noteLines = d.noteLines
        caption = Self.caption(d.caption, workday: p?.workdayIndex != nil)
        // The large widget has no list, so its caption also says how much of the limit is used.
        if let p, p.workdayIndex != nil, p.cap > 0 {
            let pct = p.isWeekly ? Rounded.whole(p.spendNow) : Fmt.capPercent(used: p.spendNow, limit: p.cap)
            caption += " \u{2022} \(pct)% of \(p.isWeekly ? "week" : "cap") used"
        }
        let out = p?.capUsedUp == true
        pace = out ? .farAhead : st.paceState
        let a = p?.allowance ?? 0
        todayFill = out ? 1 : (a > 0 ? min(1, max(0, (p?.spentToday ?? 0) / a)) : 0)
        let mark = out || a <= 0 ? nil : p?.paceMarkDollars.map { min(1, max(0, $0 / a)) }
        tick = mark
        tickLabel = mark == nil ? nil : d.paceTimeLabel
        // The widget's chart tops out at the tallest bar (the popover's keeps room for 2 shares).
        // A week's keeps room above the even share, as the comp does (190 pt for a 165 pt share).
        let share = chart?.weekly == true ? (chart?.lineHeight ?? 0) * 190 / 165 : 0
        let top = max(chart?.days.map(\.height).max() ?? 0, share, 0.01)
        days = (chart?.days ?? []).map {
            Day(kind: $0.kind.rawValue, height: $0.height / top, share: min($0.shareHeight, $0.height) / top,
                fill: $0.fillHeight / top, colorHeight: $0.colorHeight, empty: $0.empty,
                label: $0.label, faded: $0.faded ? true : nil)
        }
        line = min(1, (chart?.lineHeight ?? 0) / top)
        lineInFront = chart?.lineInFront ?? false
        firstRun = st.reading == nil
        stale = st.stale && st.reading != nil
        if st.reading == nil, FirstRun.noCap(st.lastError) {
            headline = "No spend cap"
            paceLines = []
            noteLines = ["\(Brand.name) needs a Claude account with a monthly spend cap or a weekly limit."]
        }
    }

    /// The popover's caption without its ending: "Workday 13 of 23". Other days keep what says
    /// where the month is ("Day off • 10 workdays left").
    static func caption(_ s: String, workday: Bool) -> String {
        let parts = s.components(separatedBy: " \u{2022} ")
        if workday { return parts[0] }
        return parts.filter { !$0.hasPrefix("height is") && !$0.hasPrefix("auto re-paced") && !$0.hasPrefix("re-paced") }
            .joined(separator: " \u{2022} ")
    }

    /// Small widget: the amount, and the words under it ("$27", "left today").
    public var amountAndRest: (amount: String?, rest: String) {
        guard let sp = headline.firstIndex(of: " "), headline.hasPrefix("$") || headline[..<sp].hasSuffix("%") else { return (nil, headline) }
        return (String(headline[..<sp]), String(headline[headline.index(after: sp)...]))
    }

    /// The look without the moving now tick: macOS is asked for a redraw when this changes.
    public var withoutTick: WidgetContent {
        var c = self
        c.tick = nil
        c.tickLabel = nil
        return c
    }
}

/// widget/widget.json: what the widgets draw now and over the next day, so the now tick moves
/// and an old reading dims without the app asking macOS for a redraw each minute.
public struct WidgetFile: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var date: Date
        public var content: WidgetContent
        public init(date: Date, content: WidgetContent) { self.date = date; self.content = content }
    }

    /// The palette's id (nil: the default).
    public var palette: String?
    public var entries: [Entry]

    public init(palette: String?, entries: [Entry]) { self.palette = palette; self.entries = entries }

    /// Every 5 minutes for an hour, then hourly for a day.
    public static let offsets: [TimeInterval] = (0...12).map { Double($0) * 300 } + (2...24).map { Double($0) * 3600 }

    public static func build(engine: Engine, now: Date, offsets: [TimeInterval] = offsets) -> WidgetFile {
        WidgetFile(palette: engine.settingsStore.load().palette, entries: offsets.map { o in
            let t = now.addingTimeInterval(o)
            let st = engine.status(now: t, write: false)
            let chart = st.plan.map { ChartModel.build(plan: $0, series: engine.series(now: t)) }
                ?? st.display.firstRunDays.map { ChartModel.placeholder(days: $0, today: st.display.firstRunToday) }
            return Entry(date: t, content: WidgetContent(status: st, chart: chart))
        })
    }

    /// The entries still to show at `now`: the latest one already due, then the rest.
    public func due(at now: Date) -> [Entry] {
        let i = entries.lastIndex { $0.date <= now } ?? 0
        return Array(entries.dropFirst(i))
    }
}
