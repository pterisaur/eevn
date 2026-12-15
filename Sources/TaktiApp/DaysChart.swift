import AppKit
import TaktiCore
import PaceCore
import SwiftUI

/// The daily bars: height is each day's spend on one stable dollar scale, color follows
/// height against the even-share line (B+ vibrant). Today fills from the bottom.
struct DaysChart: View {
    let model: ChartModel
    var faded = false
    /// Test aid: show this day's tooltip on appear (snapshots of the hover state).
    var showTipAt: Int? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var hovered: Int?
    @State private var tipFor: Int?
    @FocusState private var focused: Bool

    static let width: CGFloat = 308
    static let gap: CGFloat = 2
    static let top: CGFloat = 48

    var days: [ChartDay] { model.days }
    var barWidth: CGFloat {
        let n = CGFloat(max(1, days.count))
        return (Self.width - Self.gap * (n - 1)) / n
    }
    func x(_ i: Int) -> CGFloat { CGFloat(i) * (barWidth + Self.gap) }

    var body: some View {
        let t = Theme(scheme)
        ZStack(alignment: .topLeading) {
            // The even-share hairline, behind the bars.
            Rectangle().fill(t.secondary.opacity(0.22))
                .frame(width: Self.width, height: 0.5)
                .offset(y: Self.top - CGFloat(model.lineHeight) - 0.25)
                .opacity(faded ? 0.45 : 1)
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                bar(d, t)
                    .frame(width: barWidth, height: Self.top, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hover(i) } else if hovered == i { hover(nil) }
                    }
                    .offset(x: x(i))
                    .opacity(faded ? 0.45 : 1)
                    .accessibilityElement()
                    .accessibilityLabel(model.accessibilityLabel(i))
                    .accessibilityAddTraits(.isImage)
            }
            if let i = days.firstIndex(where: { $0.kind == .today }) {
                Circle().fill(t.todayDot).frame(width: 4, height: 4)
                    .offset(x: x(i) + barWidth / 2 - 2, y: Self.top + 4)
                    .accessibilityHidden(true)
            }
            if let i = tipFor, i < days.count { tooltip(days[i], index: i) }
        }
        .frame(width: Self.width, height: 56, alignment: .topLeading)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Daily spend, one bar per workday")
        .onAppear {
            if let i = showTipAt { hovered = i; tipFor = i }
        }
    }

    func move(_ by: Int) -> KeyPress.Result {
        guard let n = model.step(from: hovered, by: by) else { return .ignored }
        hovered = n
        tipFor = n
        return .handled
    }

    func hover(_ i: Int?) {
        hovered = i
        tipFor = nil
        guard let i else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if hovered == i { tipFor = i }
        }
    }

    @ViewBuilder func bar(_ d: ChartDay, _ t: Theme) -> some View {
        let lift = hovered.map { days.indices.contains($0) && days[$0].id == d.id } ?? false
        switch d.kind {
        case .past:
            RoundedRectangle(cornerRadius: 2)
                .fill(t.bar(height: d.colorHeight, line: model.lineHeight))
                .overlay(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(lift ? 0.12 : 0)))
                .frame(height: CGFloat(min(48, d.height)))
        case .future:
            if d.empty {
                Rectangle().fill(t.unspent).frame(height: 1)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(t.unspent)
                    .overlay(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(lift ? 0.12 : 0)))
                    .frame(height: CGFloat(min(48, d.height)))
            }
        case .today:
            todayColumn(d, t, lift: lift)
        }
    }

    /// One shape: the carryover block and the spend fill are drawn inside it, clipped.
    func todayColumn(_ d: ChartDay, _ t: Theme, lift: Bool) -> some View {
        let h = CGFloat(d.height)
        let shown = min(Self.top, h)
        let share = CGFloat(min(d.shareHeight, d.height))
        let fill = CGFloat(d.fillHeight)
        return ZStack(alignment: .bottom) {
            t.unspent
            if h > share + 0.01 && fill < h - 0.01 {
                // The carried-over part above the plan height.
                VStack(spacing: 0) {
                    t.carryFill().frame(height: max(0, h - share))
                    Color.clear.frame(height: share)
                }
                .frame(height: h, alignment: .bottom)
            }
            t.bar(height: d.colorHeight, line: model.lineHeight).frame(height: min(fill, h))
            Color.white.opacity(lift ? 0.12 : 0)
        }
        .frame(height: h, alignment: .bottom)
        .frame(height: shown, alignment: .bottom)
        // The chart scale includes today, so the column always fits: one rounded shape, no fade.
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    func tooltip(_ d: ChartDay, index i: Int) -> some View {
        let t = Theme(scheme)
        // Measured, not guessed, so the edge clamp uses the real width.
        let est = ceil((d.tooltip as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width) + 16
        // The chart may draw into the 28 pt above it (inside the popover), never past its sides.
        let c = TooltipPlacement.center(anchorX: x(i) + barWidth / 2, anchorTop: Self.top - CGFloat(min(48, d.height)),
                                        size: CGSize(width: est, height: 22),
                                        bounds: CGRect(x: 0, y: -28, width: Self.width, height: 56 + 28))
        return Text(d.tooltip)
            .font(.system(size: 11))
            .foregroundStyle(t.primary)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(t.dark ? Color(hex: 0x323232) : Color.white)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2))
            .position(x: c.x, y: c.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Keys only for what the chart contains.
struct ChartLegend: View {
    let model: ChartModel
    var faded = false
    @Environment(\.colorScheme) private var scheme

    var hasSpent: Bool { model.days.contains { $0.kind == .past || ($0.kind == .today && $0.fillHeight > 0) } }
    var hasUnspent: Bool { model.days.contains { $0.kind == .future || ($0.kind == .today && $0.fillHeight < $0.height) } }

    var body: some View {
        content
            .frame(width: DaysChart.width, alignment: .leading)
            .frame(height: 12)
            .clipped()
    }

    /// The keys at their natural width (the snapshot harness checks this fits in 308 pt).
    var content: some View {
        let t = Theme(scheme)
        return HStack(spacing: 12) {
            if hasSpent {
                HStack(spacing: 4) {
                    Text("under").lineLimit(1).fixedSize()
                    RoundedRectangle(cornerRadius: 2).fill(t.spectrum).frame(width: 28, height: 8)
                    Text("over").lineLimit(1).fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Color: blue under the share, crimson over")
            }
            if hasUnspent {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(t.unspent).frame(width: 8, height: 8)
                    Text("unspent").lineLimit(1).fixedSize()
                }
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(t.secondary)
        .opacity(faded ? 0.45 : 1)
    }
}
