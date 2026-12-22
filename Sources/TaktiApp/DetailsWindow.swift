import Charts
import TaktiCore
import PaceCore
import SwiftUI

/// The This month window: the month's daily spend and logged cost, titled "This month" in a
/// transparent title bar, with the Settings gear beside the Table switch. Days off, Settings
/// and the changelog live in the Settings window.
struct DetailsWindow: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    init(model: AppModel) {
        self.model = model
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsView.contentBackground(dark: scheme == .dark).frame(height: WindowChrome.titleBar)
            MonthView(model: model).padding(.horizontal, 24).padding(.bottom, 16)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 900, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity, alignment: .topLeading)
        .background(SettingsView.contentBackground(dark: scheme == .dark))
        .environment(\.palette, model.settings.scheme)
        .navigationTitle(Self.title(model))
    }

    static func title(_ model: AppModel) -> String { model.status.plan?.isWeekly == true ? "This week" : "This month" }
}

/// A label and a Semibold value with tabular figures.
struct ValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// One row of a This month table: label in secondary text, value Semibold with tabular
/// figures, 13 pt, 28 pt tall with 12 pt side padding (the comp's "Row" frames).
struct TableRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(.primary)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(height: 28)
        .accessibilityElement(children: .combine)
    }
}

/// A This month table: the heading above, the rows in one group box (the Settings group
/// style: 8 pt corners, group background, hairline edge, dividers between rows), the note below.
struct TableGroup<Content: View>: View {
    let title: String
    let note: String
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            VStack(spacing: 0) {
                _VariadicView.Tree(DividedLayout()) { content }
            }
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8).fill(WindowColors.group(scheme == .dark)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: scheme == .dark ? 0x3A3A3C : 0xDCDCDC), lineWidth: 0.5))
            if !note.isEmpty {
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - This month

struct MonthView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette
    @State private var selected: String?
    @State private var showTable = false
    @State private var chartWidth: CGFloat = 900

    /// `selectedAt`: test aid, opens with that day hovered.
    init(model: AppModel, selectedAt: String? = nil) {
        self.model = model
        _selected = State(initialValue: selectedAt)
    }

    var points: [DayPoint] { model.series }
    /// The rest of the month after today: future workdays at their budget, in the unspent gray.
    var future: [FutureDay] { model.status.plan.map { MonthRest.days(plan: $0) } ?? [] }
    var allDays: [String] { points.map(\.date) + future.map(\.date) }
    var todayDate: String? { points.first { $0.isToday }?.date }

    var body: some View {
        ScrollView { content }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(weekly ? "Daily use" : "Daily spend").font(.headline)
                Spacer()
                Toggle("Table", isOn: $showTable).toggleStyle(.switch).controlSize(.small)
                GearButton { SettingsFront.show(model: model) }
            }
            if model.status.reading != nil { let d = model.status.display
                HStack(spacing: 24) {
                    Text(weekly ? "Weekly limit" : "Monthly cap").foregroundStyle(.secondary)
                    Text("\(d.capUsed)\(weekly ? " used" : "") \u{2022} resets \(d.resets)").fontWeight(.semibold).monospacedDigit()
                }
                .font(.system(size: 13))
                .accessibilityElement(children: .combine)
            }
            if points.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No reading yet.").foregroundStyle(.secondary)
                    if model.status.reading == nil, let n = model.status.display.notice {
                        Text(n).foregroundStyle(.secondary).frame(maxWidth: 560, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if showTable {
                dayTable
            } else {
                detailsCaption
                // A stale reading fades the chart and its legend together, as in the popover.
                chart.opacity(model.status.stale ? 0.45 : 1)
                if let c = model.chart { ChartLegend(model: c, faded: model.status.stale) }
            }
            if weekly { WeekCards(model: model) } else { HStack(alignment: .top, spacing: 16) {
                loggedCostCard.frame(maxWidth: .infinity, alignment: .topLeading)
                breakdown.frame(maxWidth: .infinity, alignment: .topLeading)
            } }
        }
        .padding(.top, WindowChrome.contentTop).padding(.bottom, 8)
    }

    /// The original plan share: a re-pace never moves the line or recolors a bar.
    var lineDollars: Double { model.status.plan?.originalShare ?? 0 }
    var scale: Double { model.chart?.scale ?? 1 }
    var weekly: Bool { model.status.plan?.isWeekly == true }
    /// A bar's part of its slot: a week has eight wide slots, so its bars stay bars.
    var barRatio: CGFloat { weekly ? 0.43 : 0.7 }
    /// Today's whole allowance, drawn behind today's use; nothing on a day off.
    var todayAllowance: Double? { model.status.plan?.allowance.flatMap { $0 > 0 ? $0 : nil } }
    /// The top of a week's percent axis: the next 10% above the tallest bar, at least 20%.
    var weekTop: Double {
        let tallest = (points.map(\.dollars) + future.map(\.budget) + [lineDollars, todayAllowance ?? 0]).max() ?? 0
        return max(20, (tallest / 10).rounded(.up) * 10)
    }

    func color(_ p: DayPoint) -> Color {
        // On a week, a day cut short by a reset is colored against its own share.
        let w = weekly ? p.weight ?? 1 : 1
        return Theme(scheme, palette).bar(height: Heights.colorHeight(w > 0 ? p.dollars / w : p.dollars, originalShare: lineDollars), line: Heights.colorLine)
    }

    var chart: some View {
        Chart {
            ForEach(points.filter { !$0.isWorkday }) { p in
                RectangleMark(x: .value("Day", p.date), yStart: nil, yEnd: nil, width: .ratio(1))
                    .foregroundStyle(Color.secondary.opacity(0.08))
            }
            ForEach(future.filter { !$0.isWorkday }) { f in
                RectangleMark(x: .value("Day", f.date), yStart: nil, yEnd: nil, width: .ratio(1))
                    .foregroundStyle(Color.secondary.opacity(0.08))
            }
            ForEach(future.filter { $0.isWorkday }) { f in
                BarMark(x: .value("Day", f.date), y: .value("Budget", f.budget), width: .ratio(barRatio))
                    .foregroundStyle(Theme(scheme, palette).unspent)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            if let a = todayAllowance, let d = todayDate {
                BarMark(x: .value("Day", d), yStart: .value("From", 0), yEnd: .value("Allowance", a), width: .ratio(barRatio))
                    .foregroundStyle(Theme(scheme, palette).unspent)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            ForEach(points) { p in
                BarMark(x: .value("Day", p.date), yStart: .value("From", 0), yEnd: .value("Spent", p.dollars), width: .ratio(barRatio))
                    .foregroundStyle(color(p))
                    .opacity(p.beforeReset == true ? 0.3 : 1)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            if lineDollars > 0 {
                RuleMark(y: .value("Even share", lineDollars))
                    .foregroundStyle(Theme(scheme, palette).secondary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let s = selected, let p = points.first(where: { $0.date == s }),
                   let plot = proxy.plotFrame.map({ geo[$0] }),
                   let x = proxy.position(forX: p.date), let y0 = proxy.position(forY: 0.0),
                   let y1 = proxy.position(forY: p.dollars) {
                    // The hovered bar's outline, the bar's own size: nothing moves.
                    let w = plot.width / CGFloat(max(1, allDays.count)) * barRatio
                    let h = max(2, y0 - y1)
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                        .frame(width: w, height: h)
                        .position(x: plot.minX + x, y: plot.minY + y1 + h / 2 - (y0 - y1 < 2 ? 2 - (y0 - y1) : 0))
                        .allowsHitTesting(false)
                }
            }
        }
        .chartXScale(domain: allDays)
        .modifier(PercentScale(top: weekly ? weekTop : nil))
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: labeledDays) { v in
                AxisValueLabel {
                    if let d = v.as(String.self) {
                        // Today: the today dot under its bar, then its day in the primary label
                        // color. Every day keeps the dot's room, so the days stay in one line.
                        let t = Theme(scheme, palette), today = d == todayDate
                        VStack(spacing: 2) {
                            Circle().fill(today ? t.todayDot : .clear).frame(width: 4, height: 4)
                            if today { Text(shortDay(d)).fontWeight(.semibold).foregroundStyle(t.todayDot) } else { Text(shortDay(d)) }
                        }
                        .accessibilityLabel(today ? "Today, \(shortDay(d))" : shortDay(d))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: weekly ? .stride(by: 10) : .automatic) { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                // Whole-dollar ticks never show cents ("$0", "$5"), as in the comp.
                AxisValueLabel { if let d = v.as(Double.self) { Text(weekly ? "\(Int(d))%" : d == d.rounded() && abs(d) < 10 ? "$\(Int(d))" : Money.short(d)) } }
            }
        }
        .frame(height: 226)
        .background(GeometryReader { g in
            Color.clear.onAppear { chartWidth = g.size.width }.onChange(of: g.size.width) { _, w in chartWidth = w }
        })
        .accessibilityLabel("Daily Claude \(weekly ? "use this week" : "spend this month"), colored against the even share")
    }

    /// The caption above the chart: the hovered day's date and spend, or the default text.
    /// One line, fixed height, so nothing shifts as the hover moves.
    var detailsCaption: some View {
        let p = selected.flatMap { s in points.first { $0.date == s } }
        return Text(p.map { HoverCaption.details($0, plan: model.status.plan) } ?? model.status.display.caption)
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .frame(height: 18, alignment: .leading)
            .accessibilityHidden(p != nil)
    }

    var dayTable: some View {
        Table(points) {
            TableColumn("Day") { p in Text(Fmt.day(p.date)) }
            TableColumn(weekly ? "Used" : "Spent") { p in Text((weekly ? Amount(percent: true).whole(p.dollars) : Money.full(p.dollars)) + (p.estimated ? " (est.)" : "")).fontWeight(.semibold).monospacedDigit() }
            TableColumn(weekly ? "Counts" : "Workday") { p in Text(p.beforeReset == true ? "Before the reset" : p.isWorkday ? "Yes" : "Day off") }
            TableColumn("Source") { p in Text(weekly ? (p.estimated ? "Spread between readings" : "Account readings") : p.estimated ? "Estimated from logs" : "Cap readings") }
        }
        .frame(height: 260)
    }

    /// Logged cost as the comp's boxed table: the heading above, 28 pt rows with dividers in
    /// one group box (the Settings group style), the note below.
    @ViewBuilder var loggedCostCard: some View {
        TableGroup(title: "Logged cost (est.)",
                   note: "Estimated from Claude Code and Cowork logs on this Mac. Other is Monthly cap used minus what they show.") {
            if let lc = model.loggedCost, lc.localEmpty, let o = lc.other {
                TableRow(label: LoggedCost.otherLabel, value: Money.full(o))
            } else if let lc = model.loggedCost {
                TableRow(label: "Today", value: PopoverView.withTokens(Money.full(lc.today), lc.todayTokens))
                TableRow(label: lc.last30Label, value: PopoverView.withTokens(Money.full(lc.last30), lc.tokens))
                if let u = lc.unpricedDetail {
                    Text(LoggedCost.unpricedNote).font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
                        .help(u).accessibilityLabel("Some models unpriced. \(u)")
                }
                ForEach(lc.models, id: \.name) { m in
                    TableRow(label: m.name, value: "\(Money.full(m.dollars)) \u{2022} \(Int((m.share * 100).rounded()))%")
                }
                ForEach(lc.sources, id: \.name) { s in
                    TableRow(label: "\(s.name) this cycle", value: Money.full(s.dollars))
                }
                if let o = lc.other { TableRow(label: LoggedCost.otherLabel, value: Money.full(o)) }
                if let t = lc.tokens {
                    TableRow(label: "Input tokens", value: Self.tokens(t.input))
                    TableRow(label: "Output tokens", value: Self.tokens(t.output))
                    TableRow(label: "Cache reads", value: Self.tokens(t.cacheRead))
                    TableRow(label: "Cache writes", value: Self.tokens(t.cacheWrite))
                }
            } else {
                TableRow(label: "No log scan yet.", value: "")
            }
        }
    }

    static func tokens(_ n: Double) -> String { Tokens.row(n) }

    /// " \u{2022} 56%": a project's part of all the projects logged.
    static func share(_ d: Double, of all: [LocalReport.Item]) -> String {
        let sum = all.reduce(0) { $0 + $1.dollars }
        return sum > 0 ? " \u{2022} \(Int((d / sum * 100).rounded()))%" : ""
    }

    @ViewBuilder var breakdown: some View {
        if let r = model.report {
            let top = Array(r.projects.prefix(6))
            let rest = r.projects.dropFirst(6).reduce(0) { $0 + $1.dollars }
            TableGroup(title: "By project",
                       note: "Claude Code and Cowork on this Mac only, so it will not add up to Monthly cap used.") {
                ForEach(top + (rest > 0 ? [LocalReport.Item(name: "Other", dollars: rest)] : []), id: \.name) { i in
                    TableRow(label: i.name, value: Money.full(i.dollars) + Self.share(i.dollars, of: r.projects))
                }
            }
        }
    }

    /// The plot is the chart minus the y-axis labels (about 44 pt).
    var axisStep: Int {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let widest = allDays.map { (shortDay($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return AxisLabels.step(count: allDays.count, plotWidth: Double(chartWidth - 44), labelWidth: Double(widest))
    }

    var labeledDays: [String] {
        let days = allDays
        let today = todayDate.flatMap { days.firstIndex(of: $0) }
        return AxisLabels.indices(count: days.count, step: axisStep, today: today).map { days[$0] }
    }

    func shortDay(_ iso: String) -> String {
        let n = String(iso.suffix(2)).replacingOccurrences(of: "^0", with: "", options: .regularExpression)
        guard weekly else { return n }
        // "Thu 17 \u{2022} from 3 PM": a week starts and ends at its reset time.
        var s = "\(Fmt.weekday(iso)) \(n)"
        if let r = model.status.reading?.resetsAt {
            let hour = Fmt.shortHour(model.engine.calendar().clock(r).hours)
            if iso == allDays.first { s += " \u{2022} from \(hour)" }
            if iso == allDays.last { s += " \u{2022} until \(hour)" }
        }
        return s
    }
}

/// A fixed percent axis for a week; a month's dollar axis stays automatic.
struct PercentScale: ViewModifier {
    let top: Double?
    func body(content: Content) -> some View {
        if let top { content.chartYScale(domain: 0...top) } else { content }
    }
}

// MARK: - This week's cards

/// The This week window below the chart: what the account reports, in percent of its limits, and
/// what this Mac's logs add up to, in dollars and tokens that are labeled as estimates.
struct WeekCards: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                account
                projects
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            logged.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    func pct(_ d: Double) -> String { Amount(percent: true).whole(d) }

    @ViewBuilder var account: some View {
        if let w = model.status.reading?.weekly, !(w.apps.isEmpty && w.models.isEmpty && w.extraUsage == nil) {
            TableGroup(title: "From your account", note: w.apps.isEmpty ? "" : "App rows are shares of the weekly limit, across every device.") {
                ForEach(w.apps, id: \.name) { TableRow(label: $0.name, value: pct($0.percent)) }
                ForEach(w.models, id: \.name) { TableRow(label: "\($0.name) limit used", value: pct($0.percent)) }
                if let h = w.fiveHourPercent { TableRow(label: "5-hour limit used", value: pct(h)) }
                if let x = w.extraUsage { TableRow(label: "Extra usage", value: Self.extra(x)) }
            }
        }
    }

    /// "Off", or what it has cost and its limit when the account says.
    static func extra(_ x: WeeklyDetails.ExtraUsage) -> String {
        guard x.on else { return "Off" }
        guard let used = x.usedDollars else { return "On" }
        return Money.full(used) + (x.limitDollars.map { $0 > 0 ? " of \(Money.full($0))" : "" } ?? "")
    }

    @ViewBuilder var projects: some View {
        if let r = model.report, !r.projects.isEmpty {
            let top = Array(r.projects.prefix(6))
            let rest = r.projects.dropFirst(6).reduce(0) { $0 + $1.dollars }
            TableGroup(title: "By project (est.)", note: "From logs on this Mac only.") {
                ForEach(top + (rest > 0 ? [LocalReport.Item(name: "Other", dollars: rest)] : []), id: \.name) { i in
                    TableRow(label: i.name, value: Money.full(i.dollars) + MonthView.share(i.dollars, of: r.projects) + " of est.")
                }
            }
        }
    }

    var logged: some View {
        TableGroup(title: "Logged on this Mac (est.)",
                   note: "Estimated from logs at API list prices. It isn\u{2019}t what the plan charges and isn\u{2019}t used for pace.") {
            if let lc = model.loggedCost {
                TableRow(label: "This week", value: PopoverView.withTokens(Money.full(lc.last30), lc.tokens))
                if let u = lc.unpricedDetail {
                    Text(LoggedCost.unpricedNote).font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
                        .help(u).accessibilityLabel("Some models unpriced. \(u)")
                }
                ForEach(lc.models, id: \.name) { m in
                    TableRow(label: m.name, value: "\(Money.full(m.dollars)) \u{2022} \(Int((m.share * 100).rounded()))% of est.")
                }
                if let t = lc.tokens {
                    TableRow(label: "Input tokens", value: Tokens.row(t.input))
                    TableRow(label: "Output tokens", value: Tokens.row(t.output))
                    TableRow(label: "Cache reads", value: Tokens.row(t.cacheRead))
                    TableRow(label: "Cache writes", value: Tokens.row(t.cacheWrite))
                }
            } else {
                TableRow(label: "No logs read for this week yet.", value: "")
            }
        }
    }
}

// MARK: - Change log with undo

/// The changelog as a plain table: no zebra stripes, rows split by 1 pt lines in the strong
/// separator color, a matching border, no line under the last row, and every cell in the
/// primary text color.
struct ChangesTable: View {
    let changes: [ChangeEntry]
    let undone: Set<String>
    @Environment(\.colorScheme) private var scheme

    var line: Color { scheme == .dark ? Color(hex: 0x525252) : Color(hex: 0xD1D1D1) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                row(Text("When"), Text("Who"), Text("Change")).fontWeight(.semibold)
                ForEach(changes) { c in
                    line.frame(height: 1)
                    row(Text(c.at, format: .dateTime.month(.abbreviated).day().hour().minute()),
                        Text(ChangelogSheet.column(c.source)),
                        Text(c.change).strikethrough(undone.contains(c.id)))
                }
            }
        }
        .foregroundStyle(.primary)
        .background(WindowColors.group(scheme == .dark))
        .overlay(Rectangle().strokeBorder(line, lineWidth: 1))
    }

    func row(_ when: Text, _ who: Text, _ change: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            when.frame(width: 130, alignment: .leading)
            who.frame(width: 120, alignment: .leading)
            change.frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
