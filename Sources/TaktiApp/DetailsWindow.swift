import Charts
import TaktiCore
import PaceCore
import SwiftUI

struct DetailsWindow: View {
    @ObservedObject var model: AppModel
    @State private var tab: Int
    @Environment(\.colorScheme) private var scheme

    init(model: AppModel, tab: Int = 0) {
        self.model = model
        _tab = State(initialValue: tab)
    }

    static let tabs = ["This month", "Days off", "Settings", "Changes"]

    var body: some View {
        page
            .frame(minWidth: 1000, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity, alignment: .topLeading)
            .background(SettingsView.contentBackground(dark: scheme == .dark))
            .environment(\.palette, model.settings.scheme)
            .toolbar {
                ToolbarItem(placement: .principal) { tabPicker }
            }
            .navigationTitle("")
            .background(TitlebarName())
    }

    /// The comp's tab strip: a segmented control in the title bar.
    var tabPicker: some View {
        Picker("Section", selection: $tab) {
            ForEach(Self.tabs.indices, id: \.self) { i in Text(Self.tabs[i]).tag(i) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder var page: some View {
        switch tab {
        case 1: DaysOffView(model: model)
        case 2: SettingsView(model: model)
        case 3: ChangesView(model: model).padding(16)
        default: MonthView(model: model).padding(16)
        }
    }
}

/// The app's name at the top right of the title bar, as in the comp (a trailing title bar
/// accessory; toolbar items on macOS 14 cannot pin to the far right).
struct TitlebarName: NSViewRepresentable {
    final class Host: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window, !w.titlebarAccessoryViewControllers.contains(where: { $0.identifier?.rawValue == "takti-name" }) else { return }
            let label = NSTextField(labelWithString: Brand.name)
            label.font = .systemFont(ofSize: 13)
            label.textColor = .secondaryLabelColor
            let size = label.fittingSize
            // As tall as the title bar, so the name centers on the tab strip.
            let barH = max(28, w.frame.height - w.contentLayoutRect.height)
            let box = NSView(frame: NSRect(x: 0, y: 0, width: size.width + 20, height: barH))
            label.frame = NSRect(x: 4, y: (barH - size.height) / 2, width: size.width, height: size.height)
            label.autoresizingMask = [.minYMargin, .maxYMargin]
            box.addSubview(label)
            let vc = NSTitlebarAccessoryViewController()
            vc.identifier = NSUserInterfaceItemIdentifier("takti-name")
            vc.view = box
            vc.layoutAttribute = .trailing
            w.addTitlebarAccessoryViewController(vc)
        }
    }

    func makeNSView(context: Context) -> NSView { Host() }
    func updateNSView(_ v: NSView, context: Context) {}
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
                    let w = plot.width / CGFloat(max(1, points.count)) * 0.7
                    let h = max(2, y0 - y1)
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                        .frame(width: w, height: h)
                        .position(x: plot.minX + x, y: plot.minY + y1 + h / 2 - (y0 - y1 < 2 ? 2 - (y0 - y1) : 0))
                        .allowsHitTesting(false)
                }
            }
        }
        .chartXScale(domain: points.map(\.date))
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: labeledDays) { v in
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
                Text("Claude Code and Cowork on this Mac only, so it will not add up to Monthly cap used.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The plot is the chart minus the y-axis labels (about 44 pt).
    var axisStep: Int {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let widest = points.map { (shortDay($0.date) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return AxisLabels.step(count: points.count, plotWidth: Double(chartWidth - 44), labelWidth: Double(widest))
    }

    var labeledDays: [String] {
        let today = points.firstIndex { $0.isToday }
        return AxisLabels.indices(count: points.count, step: axisStep, today: today).map { points[$0].date }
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
