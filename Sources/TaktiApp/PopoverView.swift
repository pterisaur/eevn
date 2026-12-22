import TaktiCore
import PaceCore
import SwiftUI

/// The menu bar popover, "Cool to warm B+ vibrant". One pace state and one pace color per
/// view: the lines under the headline hold the only pace words.
struct PopoverView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @AppStorage("loggedCostExpanded", store: Prefs.defaults) private var loggedExpanded = false
    /// Test aid: open with this day's tooltip showing.
    /// Test aid: open with this bar hovered (snapshots of the hover state).
    var tipAt: Int? = nil
    @State private var hoverDay: Int?

    var st: Status { model.status }
    var d: Display { st.display }
    var weekly: Bool { st.plan?.isWeekly == true }
    var t: Theme { Theme(scheme, model.settings.scheme) }
    var paceColor: Color { t.pace(st.plan?.capUsedUp == true ? .farAhead : st.paceState) }
    var paceTextColor: Color { t.paceText(st.plan?.capUsedUp == true ? .farAhead : st.paceState) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The Settings gear at the top right, beside (not on top of) the headline's box.
            ZStack(alignment: .topTrailing) {
                headline.frame(maxWidth: .infinity, alignment: .leading)
                GearButton { SettingsFront.show(model: model) }.padding(.top, 5)
            }
            .padding(.bottom, 16)
            chartBlock
            if let n = d.notice { notice(n).padding(.top, 12) }
            divider.padding(.top, model.chart == nil ? 16 : Layout.legendToDivider).padding(.bottom, 16)
            // Weekly plans are paced in percent; their logged cost is in the This week window.
            if !weekly {
                loggedCost
                divider.padding(.vertical, 16)
            }
            details
                .padding(.bottom, 16)
            actions
            if model.loginItem?.needsApproval == true {
                Button(LoginItemState.approvalHint) {
                    if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                        NSWorkspace.shared.open(u)
                    }
                }
                .buttonStyle(HoverLinkStyle(color: t.secondary))
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
            if let e = model.lastActionError {
                Text(e).font(.system(size: 11)).foregroundStyle(t.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .environment(\.palette, model.settings.scheme)
        .padding(.bottom, 14)
        .frame(width: 340, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(t.background)
        .background(GeometryReader { g in PopoverWindowFitter(height: g.size.height) })
    }

    // MARK: Headline

    var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(d.headline)
                .font(DisplayFont.font(size: 28))
                .foregroundStyle(t.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 34, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(d.paceLines, id: \.self) { line in
                    Text(line).font(.system(size: 13)).foregroundStyle(paceTextColor).frame(height: 16)
                }
                ForEach(d.noteLines, id: \.self) { line in
                    Text(line).font(.system(size: 13)).foregroundStyle(t.secondary).frame(height: 16)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Today bar, then caption, chart, legend

    /// Today first, then the month: the caption line sits directly above the chart and is the
    /// fixed place for the hovered bar's text (one line, fixed height, so nothing shifts).
    @ViewBuilder var chartBlock: some View {
        let chart = model.chart
        VStack(alignment: .leading, spacing: 0) {
            if st.reading != nil {
                TodayBar(status: st, color: paceColor)
                    .opacity(st.stale ? 0.45 : 1)
                    .padding(.bottom, Layout.todayToCaption)
            }
            caption
            if let chart {
                DaysChart(model: chart, faded: st.stale && !chart.placeholder, hovered: $hoverDay)
                    .onAppear { if let i = tipAt { hoverDay = i } }
                    .padding(.top, Layout.captionToChart)
                ChartLegend(model: chart, faded: st.stale && !chart.placeholder)
                    .padding(.top, Layout.chartToLegend + (chart.days.isEmpty || st.plan?.isWeekly != true ? 0 : 5))
            }
        }
        .padding(.top, Layout.headlineToToday)
    }

    /// The top portion's sizes and gaps, in points, exact from the comp's popover frame
    /// (Today block 41 tall: 15 pt caption, 4, 22 pt bar area; then 16; the month block:
    /// 15 pt caption, 4, 60 pt chart, 4, 12 pt legend; then 16 to the divider).
    enum Layout {
        static let headlineToToday: CGFloat = 0
        static let todayToCaption: CGFloat = 16
        static let captionToChart: CGFloat = 4
        /// From the chart frame (52 pt of bars, 4, the 4 pt today dot) to the legend.
        static let chartToLegend: CGFloat = 4
        static let legendToDivider: CGFloat = 16
        static let captionFont: CGFloat = 12
        static let captionHeight: CGFloat = 15
    }

    /// The hovered bar's text, in the caption's fixed place (nil: the default caption).
    var hoverText: String? {
        guard let i = hoverDay, let c = model.chart, c.days.indices.contains(i) else { return nil }
        return c.days[i].tooltip
    }

    var caption: some View {
        HStack(spacing: 0) {
            Text(hoverText ?? d.caption)
            if hoverText == nil && d.captionUndo && !(st.plan?.autoRepace ?? false) {
                Text(" \u{2022} ")
                Button("Undo") { model.undoRepace() }
                    .buttonStyle(HoverLinkStyle(color: t.paceText(.onPace)))
                    .accessibilityLabel("Undo re-pace")
            }
        }
        .font(.system(size: Layout.captionFont))
        .foregroundStyle(t.secondary)
        .opacity(st.stale ? 0.75 : 1)
        .lineLimit(1)
        .frame(height: Layout.captionHeight)
    }

    func notice(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "clock").font(.system(size: 11))
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(t.secondary)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(t.noticeBox))
    }

    var divider: some View { Rectangle().fill(t.divider).frame(height: 1) }

    // MARK: Logged cost (est.)

    @ViewBuilder var loggedCost: some View {
        let lc = model.loggedCost
        VStack(alignment: .leading, spacing: 8) {
            Button {
                // No animation: the popover window resizes in place, top edge fixed.
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) { loggedExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Logged cost (est.)").font(.system(size: 12, weight: .medium)).foregroundStyle(t.secondary)
                    Spacer(minLength: 8)
                    if !loggedExpanded {
                        if lc?.unpricedDetail != nil {
                            Text(LoggedCost.unpricedNote).font(.system(size: 11)).foregroundStyle(t.secondary)
                        }
                        Text("\(Self.withTokens(Money.whole(Rounded.whole(lc?.today ?? 0)), lc?.todayTokens)) today")
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(t.primary)
                    }
                    Caret(direction: loggedExpanded ? .down : .right)
                        .fill(t.secondary)
                        .frame(width: loggedExpanded ? 8 : 4, height: loggedExpanded ? 4 : 8)
                        .frame(width: 8, height: 8)
                }
                .frame(height: 15)
                .contentShape(Rectangle())
                .padding(.horizontal, 6).padding(.vertical, 3)
                .hoverFill(cornerRadius: 5)
                .padding(.horizontal, -6).padding(.vertical, -3)
            }
            .buttonStyle(.plain)
            .help(lc?.unpricedDetail ?? "")
            .accessibilityLabel("Logged cost, estimated" + (lc?.unpricedDetail.map { ". \($0)" } ?? ""))
            .accessibilityValue(loggedExpanded ? "expanded" : "collapsed")
            .accessibilityHint("Shows today, the last 30 days and cost by model")

            if loggedExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if lc?.localEmpty != true {
                        row("Today", Self.withTokens(Money.whole(Rounded.whole(lc?.today ?? 0)), lc?.todayTokens))
                        row(lc?.last30Label ?? "Last 30 days", Self.withTokens(Money.whole(Rounded.whole(lc?.last30 ?? 0)), lc?.tokens))
                        ForEach(lc?.models ?? [], id: \.name) { m in
                            row(m.name, "\(Money.whole(Rounded.whole(m.dollars))) \u{2022} \(Int((m.share * 100).rounded()))%")
                        }
                        ForEach(lc?.sources ?? [], id: \.name) { s in
                            row("\(s.name) this cycle", Money.whole(Rounded.whole(s.dollars)))
                        }
                    }
                    if let o = lc?.other {
                        row(LoggedCost.otherLabel, Money.whole(Rounded.whole(o)))
                    }
                    if let u = lc?.unpricedDetail {
                        Text(LoggedCost.unpricedNote).font(.system(size: 11)).foregroundStyle(t.secondary)
                            .help(u).accessibilityLabel("Some models unpriced. \(u)")
                    }
                    Text("Estimated from Claude Code and Cowork logs on this Mac. Other is Cap used minus what they show.")
                        .font(.system(size: 11)).foregroundStyle(t.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// "$27 \u{2022} 2.1M tokens"; the amount alone when the logs carry no tokens.
    static func withTokens(_ amount: String, _ t: LocalReport.Tokens?) -> String {
        guard let t, t.total > 0 else { return amount }
        return "\(amount) \u{2022} \(Tokens.short(t.total)) tokens"
    }

    // MARK: Details list: labels Regular, values Semibold.

    var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(d.rows ?? [.init("Cap used", d.capUsed), .init("Workdays left", d.workdaysLeft),
                               .init("Resets", d.resets), .init("Reading", d.reading)], id: \.label) { row($0.label, $0.value) }
        }
    }

    func row(_ k: String, _ v: String) -> some View {
        // The comp's row: 18 tall, its 15 pt text line at the top.
        HStack {
            Text(k).font(.system(size: 12)).foregroundStyle(t.secondary)
            Spacer()
            Text(v).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(t.primary)
        }
        .frame(height: 15)
        .frame(height: 18, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    var actions: some View {
        HStack(spacing: 8) {
            Button(model.refreshing ? "Refreshing\u{2026}" : "Refresh") { Task { await model.refresh() } }
                .disabled(model.refreshing)
            if !(st.plan?.autoRepace ?? model.settings.autoRepace) {
                Button("Re-pace") { model.repace() }
                    .disabled(!(st.plan?.isWorkday ?? false) || st.plan?.capUsedUp == true)
                    .help("Spread what's left evenly over the remaining \(weekly ? "days" : "workdays"), today included")
            }
            Button("Details\u{2026}") {
                DetailsFront.buttonPressed(model: model)
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .buttonStyle(PopoverButtonStyle())
    }
}

/// Today vs pace: a 4 pt track with today's spend in the pace color, the pace tick and its time.
struct TodayBar: View {
    let status: Status
    let color: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette

    var body: some View {
        let t = Theme(scheme, palette)
        let p = status.plan
        let w = DaysChart.width
        VStack(alignment: .leading, spacing: 4) {
            Text(status.display.todayLabel)
                .font(.system(size: 12)).monospacedDigit()
                .foregroundStyle(t.secondary)
                .frame(height: 15)
                .accessibilityHidden(true)
            ZStack(alignment: .topLeading) {
                track(t, p, w)
                if let p, let a = p.allowance, a > 0, !p.capUsedUp {
                    let fill = min(1, p.spentToday / a) * w
                    // Rounded start, flat end, unless the fill runs the full width.
                    let end: CGFloat = fill >= w - 0.5 ? 2 : 0
                    UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2,
                                           bottomTrailingRadius: end, topTrailingRadius: end)
                        .fill(color).frame(width: max(0, fill), height: 4).offset(y: 2)
                    if let m = p.paceMarkDollars {
                        let x = TodayBarLayout.tickX(fraction: m / a, width: w)
                        // The now tick and its time label match the chart's today dot.
                        Rectangle().fill(t.todayDot).frame(width: 2, height: 10).offset(x: x, y: -1)
                        if let label = status.display.paceTimeLabel {
                            Text(label).font(.system(size: 10)).foregroundStyle(t.todayDot)
                                .fixedSize()
                                .frame(width: TodayBarLayout.labelWidth)
                                .offset(x: TodayBarLayout.labelX(tickX: x, width: w), y: 11)
                        }
                    }
                } else if p?.capUsedUp == true {
                    Capsule().fill(t.pace(.farAhead)).frame(width: w, height: 4).offset(y: 2)
                }
            }
            // Used up: no now tick or time label, so no room kept for them.
            .frame(width: w, height: p?.capUsedUp == true ? 8 : 22, alignment: .topLeading)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(spokenLabel)
        }
    }

    /// One VoiceOver element for the whole bar: the label, how much of today is used, and
    /// where the pace mark sits.
    var spokenLabel: String {
        var parts = [status.display.todayLabel]
        if let p = status.plan, let a = p.allowance, a > 0, !p.capUsedUp, !p.isWeekly {
            parts.append("\(Int((min(9.99, p.spentToday / a) * 100).rounded()))% used")
        }
        if let time = status.display.paceTimeLabel { parts.append("pace mark at \(time)") }
        return parts.joined(separator: ", ")
    }

    /// The track: one unspent bar, the full allowance. A carryover is not a separate segment
    /// here (the owner, 2026-12-17): the label says "incl. $X carried over" and the chart's
    /// today column keeps its striped carried-over block.
    func track(_ t: Theme, _ p: PlanResult?, _ w: CGFloat) -> some View {
        Capsule().fill(t.unspent).frame(width: w, height: 4).offset(y: 2)
    }
}

/// Keeps the menu bar popover's window exactly as tall as its content, with its top edge
/// fixed under the menu bar. Without it, expanding "Logged cost" moved the content down
/// inside a window that had not grown yet, and collapsing left blank space below.
struct PopoverWindowFitter: NSViewRepresentable {
    /// The content's measured height (a GeometryReader behind the content), so every change
    /// of height, from any cause, refits the window.
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ v: NSView, context: Context) {
        let h = height
        // Once now and once after the panel's own layout pass, which can put the old size back.
        DispatchQueue.main.async { Self.fit(v.window, height: h) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Self.fit(v.window, height: h) }
    }

    @MainActor static func fit(_ window: NSWindow?, height measured: CGFloat? = nil) {
        guard let w = window, let content = w.contentView else { return }
        if let p = w as? TaktiPanel {
            // Eevn's own panel: it keeps room around the content for its shadow.
            let h = measured ?? p.host.fittingSize.height
            if h > 1 { p.fitContent(height: h) }
            return
        }
        content.layoutSubtreeIfNeeded()
        let h = measured ?? content.fittingSize.height
        guard h > 1 else { return }
        // No minimum or maximum height may hold the window at an earlier size.
        w.minSize = NSSize(width: w.minSize.width, height: 0)
        w.contentMinSize = NSSize(width: w.contentMinSize.width, height: 0)
        w.contentMaxSize = NSSize(width: w.contentMaxSize.width, height: CGFloat.greatestFiniteMagnitude)
        guard abs(w.frame.height - h) > 0.5 else { return }
        var f = w.frame
        let top = f.maxY
        f.size.height = h
        f.origin.y = top - h
        w.setFrame(f, display: true, animate: false)
        // The system's window shadow is drawn from the window's shape when it was last
        // computed; without this it keeps the old height and looks cut off after a resize.
        w.invalidateShadow()
    }
}
