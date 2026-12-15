import TaktiCore
import PaceCore
import SwiftUI

/// The daily bars: height is each day's spend on one stable dollar scale, color follows
/// height against the even-share line (B+ vibrant). Today fills from the bottom.
struct DaysChart: View {
    let model: ChartModel
    var faded = false
    /// The hovered (or arrow-key) bar; the caption above the chart shows its text.
    @Binding var hovered: Int?
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool

    static let width: CGFloat = 308
    static let gap: CGFloat = 2
    static let top = CGFloat(Heights.top)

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
        }
        // Bars up to the 52 pt top, a 4 pt gap, the 4 pt today dot: 60 pt.
        .frame(width: Self.width, height: Self.top + 8, alignment: .topLeading)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Daily spend, one bar per workday")
    }

    func move(_ by: Int) -> KeyPress.Result {
        guard let n = model.step(from: hovered, by: by) else { return .ignored }
        hovered = n
        return .handled
    }

    func hover(_ i: Int?) { hovered = i }

    /// The hovered bar's outline: drawn inside the bar, so nothing moves or grows.
    func outline(_ on: Bool, _ t: Theme) -> some View {
        RoundedRectangle(cornerRadius: 2).strokeBorder(t.primary.opacity(on ? 0.55 : 0), lineWidth: 1)
    }

    @ViewBuilder func bar(_ d: ChartDay, _ t: Theme) -> some View {
        let lift = hovered.map { days.indices.contains($0) && days[$0].id == d.id } ?? false
        switch d.kind {
        case .past:
            RoundedRectangle(cornerRadius: 2)
                .fill(t.bar(height: d.colorHeight, line: model.colorLine))
                .overlay(outline(lift, t))
                .frame(height: CGFloat(min(Double(Self.top), d.height)))
        case .future:
            if d.empty {
                Rectangle().fill(lift ? t.primary.opacity(0.55) : t.unspent).frame(height: 1)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(t.unspent)
                    .overlay(outline(lift, t))
                    .frame(height: CGFloat(min(Double(Self.top), d.height)))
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
            t.bar(height: d.colorHeight, line: model.colorLine).frame(height: min(fill, h))
        }
        .frame(height: h, alignment: .bottom)
        .frame(height: shown, alignment: .bottom)
        // The chart scale includes today, so the column always fits: one rounded shape, no fade.
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(outline(lift, t))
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
