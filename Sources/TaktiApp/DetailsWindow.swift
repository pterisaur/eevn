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
            MonthView(model: model).padding(.horizontal, 16).padding(.bottom, 16)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 900, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity, alignment: .topLeading)
        .background(SettingsView.contentBackground(dark: scheme == .dark))
        .environment(\.palette, model.settings.scheme)
        .navigationTitle("This month")
    }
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
                Text("Daily spend").font(.headline)
                Spacer()
                Toggle("Table", isOn: $showTable).toggleStyle(.switch).controlSize(.small)
                GearButton { SettingsFront.show(model: model) }
            }
            if model.status.reading != nil { let d = model.status.display
                ValueRow(label: "Monthly cap", value: "\(d.capUsed) \u{2022} resets \(d.resets)")
                    .frame(maxWidth: 420, alignment: .leading)
            }
            if points.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No monthly cap reading yet.").foregroundStyle(.secondary)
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
            HStack(alignment: .top, spacing: 24) {
                loggedCostCard.frame(maxWidth: .infinity, alignment: .topLeading)
                breakdown.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(.vertical, 4)
    }

    /// The original plan share: a re-pace never moves the line or recolors a bar.
    var lineDollars: Double { model.status.plan?.originalShare ?? 0 }
    var scale: Double { model.chart?.scale ?? 1 }

    func color(_ p: DayPoint) -> Color {
        Theme(scheme, palette).bar(height: Heights.colorHeight(p.dollars, originalShare: lineDollars), line: Heights.colorLine)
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
                BarMark(x: .value("Day", f.date), y: .value("Budget", f.budget), width: .ratio(0.7))
                    .foregroundStyle(Theme(scheme, palette).unspent)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            ForEach(points) { p in
                BarMark(x: .value("Day", p.date), y: .value("Spent", p.dollars), width: .ratio(0.7))
                    .foregroundStyle(color(p))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            if lineDollars > 0 {
                RuleMark(y: .value("Even share", lineDollars))
                    .foregroundStyle(Theme(scheme, palette).secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let s = selected, let p = points.first(where: { $0.date == s }),
                   let plot = proxy.plotFrame.map({ geo[$0] }),
                   let x = proxy.position(forX: p.date), let y0 = proxy.position(forY: 0.0),
                   let y1 = proxy.position(forY: p.dollars) {
                    // The hovered bar's outline, the bar's own size (0.7 of its slot): nothing moves.
                    let w = plot.width / CGFloat(max(1, allDays.count)) * 0.7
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
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: labeledDays) { v in
                AxisValueLabel {
                    if let d = v.as(String.self) {
                        if d == todayDate {
                            // Today: its day number with the today dot under it, both the
                            // primary label color (the number stays in line with the others).
                            let t = Theme(scheme, palette)
                            VStack(spacing: 2) {
                                Text(shortDay(d)).foregroundStyle(t.todayDot)
                                Circle().fill(t.todayDot).frame(width: 4, height: 4)
                            }
                            .accessibilityLabel("Today, \(shortDay(d))")
                        } else {
                            Text(shortDay(d))
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel { if let d = v.as(Double.self) { Text(Money.short(d)) } }
            }
        }
        .frame(height: 220)
        .background(GeometryReader { g in
            Color.clear.onAppear { chartWidth = g.size.width }.onChange(of: g.size.width) { _, w in chartWidth = w }
        })
        .accessibilityLabel("Daily Claude spend this month, colored against the even share")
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
            TableColumn("Spent") { p in Text(Money.full(p.dollars) + (p.estimated ? " (est.)" : "")).fontWeight(.semibold).monospacedDigit() }
            TableColumn("Workday") { p in Text(p.isWorkday ? "Yes" : "Day off") }
            TableColumn("Source") { p in Text(p.estimated ? "Estimated from logs" : "Cap readings") }
        }
        .frame(height: 260)
    }

    @ViewBuilder var loggedCostCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Logged cost (est.)").font(.headline)
            if let lc = model.loggedCost, lc.localEmpty, let o = lc.other {
                ValueRow(label: LoggedCost.otherLabel, value: Money.full(o))
            } else if let lc = model.loggedCost {
                ValueRow(label: "Today", value: Money.full(lc.today))
                ValueRow(label: lc.last30Label, value: Money.full(lc.last30))
                if let u = lc.unpricedDetail {
                    Text(LoggedCost.unpricedNote).font(.callout).foregroundStyle(.secondary)
                        .help(u).accessibilityLabel("Some models unpriced. \(u)")
                }
                ForEach(lc.models, id: \.name) { m in
                    ValueRow(label: m.name, value: "\(Money.full(m.dollars)) \u{2022} \(Int((m.share * 100).rounded()))%")
                }
                ForEach(lc.sources, id: \.name) { s in
                    ValueRow(label: "\(s.name) this cycle", value: Money.full(s.dollars))
                }
                if let o = lc.other { ValueRow(label: LoggedCost.otherLabel, value: Money.full(o)) }
                if let t = lc.tokens {
                    Divider()
                    ValueRow(label: "Input tokens", value: Self.tokens(t.input))
                    ValueRow(label: "Output tokens", value: Self.tokens(t.output))
                    ValueRow(label: "Cache reads", value: Self.tokens(t.cacheRead))
                    ValueRow(label: "Cache writes", value: Self.tokens(t.cacheWrite))
                }
            } else {
                Text("No log scan yet.").foregroundStyle(.secondary).font(.callout)
            }
            Text("Estimated from Claude Code and Cowork logs on this Mac. Other is Monthly cap used minus what they show.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(WindowColors.group(scheme == .dark)))
    }

    static func tokens(_ n: Double) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", n / 1_000_000) }
        if n >= 1_000 { return String(format: "%.0fK", n / 1_000) }
        return String(Int(n))
    }

    @ViewBuilder var breakdown: some View {
        if let r = model.report {
            VStack(alignment: .leading, spacing: 8) {
                Text("By project").font(.headline)
                let top = Array(r.projects.prefix(6))
                let rest = r.projects.dropFirst(6).reduce(0) { $0 + $1.dollars }
                ForEach(top + (rest > 0 ? [LocalReport.Item(name: "Other", dollars: rest)] : []), id: \.name) { i in
                    ValueRow(label: i.name, value: Money.full(i.dollars))
                }
                Text("Claude Code and Cowork on this Mac only, so it will not add up to Monthly cap used.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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

    func shortDay(_ iso: String) -> String { String(iso.suffix(2)).replacingOccurrences(of: "^0", with: "", options: .regularExpression) }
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
