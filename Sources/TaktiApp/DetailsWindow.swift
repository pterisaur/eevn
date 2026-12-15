import Charts
import TaktiCore
import PaceCore
import SwiftUI

struct DetailsWindow: View {
    @ObservedObject var model: AppModel
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            MonthView(model: model).padding(16).tabItem { Text("This month") }.tag(0)
            DaysOffView(model: model).tabItem { Text("Days off") }.tag(1)
            SettingsView(model: model).tabItem { Text("Settings") }.tag(2)
            ChangesView(model: model).padding(16).tabItem { Text("Changes") }.tag(3)
        }
        .padding(.top, 8)
        .frame(minWidth: 1000, minHeight: 600)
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
    @State private var selected: String?
    @State private var showTable = false

    /// `selectedAt`: test aid, opens with that day's tooltip showing.
    init(model: AppModel, selectedAt: String? = nil) {
        self.model = model
        _selected = State(initialValue: selectedAt)
    }

    var points: [DayPoint] { model.series }

    var body: some View {
        ScrollView { content }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("Daily spend").font(.headline)
                Spacer()
                Toggle("Table", isOn: $showTable).toggleStyle(.switch).controlSize(.small)
            }
            if points.isEmpty {
                Text("No cap reading yet.").foregroundStyle(.secondary)
            } else if showTable {
                dayTable
            } else {
                chart
                if let c = model.chart { ChartLegend(model: c) }
            }
            HStack(alignment: .top, spacing: 24) {
                loggedCostCard.frame(maxWidth: .infinity, alignment: .topLeading)
                breakdown.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(.vertical, 4)
    }

    var lineDollars: Double { model.status.plan?.share ?? 0 }
    var scale: Double { model.chart?.scale ?? 1 }

    func color(_ p: DayPoint) -> Color {
        Theme(scheme).bar(height: Heights.height(p.dollars, scale: scale), line: Heights.height(lineDollars, scale: scale))
    }

    var chart: some View {
        Chart {
            ForEach(points.filter { !$0.isWorkday }) { p in
                RectangleMark(x: .value("Day", p.date), yStart: nil, yEnd: nil, width: .ratio(1))
                    .foregroundStyle(Color.secondary.opacity(0.08))
            }
            ForEach(points) { p in
                BarMark(x: .value("Day", p.date), y: .value("Spent", p.dollars), width: .ratio(0.7))
                    .foregroundStyle(color(p))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            if lineDollars > 0 {
                RuleMark(y: .value("Even share", lineDollars))
                    .foregroundStyle(Theme(scheme).secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let s = selected, let p = points.first(where: { $0.date == s }) {
                RuleMark(x: .value("Day", p.date))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    // Fit on both axes, so the tooltip moves down into the chart instead of being cut
                    // off at its top, and sideways at the first and last day.
                    .annotation(position: .top, alignment: .center, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tooltip(p) }
            }
        }
        .chartXScale(domain: points.map(\.date))
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: points.map(\.date).enumerated().filter { $0.offset % 3 == 0 }.map(\.element)) { v in
                AxisValueLabel { if let d = v.as(String.self) { Text(shortDay(d)) } }
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel { if let d = v.as(Double.self) { Text(Money.short(d)) } }
            }
        }
        .frame(height: 220)
        .accessibilityLabel("Daily Claude spend this month, colored against the even share")
    }

    func tooltip(_ p: DayPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Fmt.day(p.date)).font(.caption.weight(.semibold))
            Text("Spent \(Money.full(p.dollars))\(p.estimated ? " (est.)" : "")").font(.caption)
            if !p.isWorkday { Text("Day off").font(.caption) }
        }
        .padding(8)
        // Opaque, so axis labels never show through when the tooltip is fitted over them.
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .windowBackgroundColor))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.5))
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
            if let lc = model.loggedCost {
                ValueRow(label: "Today", value: Money.full(lc.today))
                ValueRow(label: lc.last30Label, value: Money.full(lc.last30))
                if let u = lc.unpricedDetail {
                    Text(LoggedCost.unpricedNote).font(.callout).foregroundStyle(.secondary)
                        .help(u).accessibilityLabel("Some models unpriced. \(u)")
                }
                ForEach(lc.models, id: \.name) { m in
                    ValueRow(label: m.name, value: "\(Money.full(m.dollars)) \u{00B7} \(Int((m.share * 100).rounded()))%")
                }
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
            Text("Estimated from Claude Code\u{2019}s logs on this Mac. The cap is the real figure.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.06)))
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
                Text("Claude Code on this Mac only, so this will not add up to the cap.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func shortDay(_ iso: String) -> String { String(iso.suffix(2)).replacingOccurrences(of: "^0", with: "", options: .regularExpression) }
}

// MARK: - Change log with undo

struct ChangesView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let u = model.undoable {
                    Text("Last change: \(u.change) (\(u.source))").font(.callout).lineLimit(1)
                } else {
                    Text("Nothing to undo.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Undo") { model.undo() }.disabled(model.undoable == nil)
            }
            let undone = Set(model.changes.compactMap(\.undoes))
            Table(model.changes.reversed()) {
                TableColumn("When") { c in Text(c.at, format: .dateTime.month(.abbreviated).day().hour().minute()) }
                    .width(min: 110, ideal: 130)
                TableColumn("Who") { c in Text(c.source) }.width(min: 50, ideal: 60)
                TableColumn("Change") { c in
                    Text(c.change).strikethrough(undone.contains(c.id)).foregroundStyle(undone.contains(c.id) ? .secondary : .primary)
                }
            }
            Text("Changes from the app, the takti command and Claude all land here. Undo steps back one change at a time.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
