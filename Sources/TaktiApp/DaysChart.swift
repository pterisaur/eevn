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
    @Environment(\.palette) private var palette
    @FocusState private var focused: Bool

    static let width: CGFloat = 308
    static let gap: CGFloat = 2
    static let top = CGFloat(Heights.top)

    var days: [ChartDay] { model.days }
    var barWidth: CGFloat {
        let n = CGFloat(max(1, days.count))
        if model.weekly { return min(24, slot - Self.gap) }
        return (Self.width - Self.gap * (n - 1)) / n
    }
    /// A week's bars are centered over their weekdays, each in an equal part of the width.
    var slot: CGFloat { Self.width / CGFloat(max(1, days.count)) }
    func x(_ i: Int) -> CGFloat { model.weekly ? CGFloat(i) * slot + (slot - barWidth) / 2 : CGFloat(i) * (barWidth + Self.gap) }
    /// Bars to the 52 pt top, a 4 pt gap and the 4 pt today dot; a week adds its 13 pt weekdays.
    var height: CGFloat { Self.top + (model.weekly ? 25 : 8) }

    var body: some View {
        let t = Theme(scheme, palette)
        ZStack(alignment: .topLeading) {
            // The even-share hairline, behind the bars; in front of them when every past bar
            // sits exactly on it, so it stays visible.
            // In front it is 1 pt in the secondary icon color (light #737373, dark #9E9E9E).
            let front = model.lineInFront
            let lineH: CGFloat = front ? 1 : 0.5
            Rectangle().fill(front ? (scheme == .dark ? Color(hex: 0x9E9E9E) : Color(hex: 0x737373)) : t.secondary.opacity(0.22))
                .frame(width: Self.width, height: lineH)
                .offset(y: Self.top - CGFloat(model.lineHeight) - lineH / 2)
                .opacity(faded ? 0.45 : 1)
                .zIndex(model.lineInFront ? 1 : 0)
                .allowsHitTesting(false)
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                bar(d, t)
                    .frame(width: barWidth, height: Self.top, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hover(i) } else if hovered == i { hover(nil) }
                    }
                    .offset(x: x(i))
                    .opacity(d.faded ? 0.3 : faded ? 0.45 : 1)
                    .accessibilityElement()
                    .accessibilityLabel(model.accessibilityLabel(i))
                    .accessibilityAddTraits(.isImage)
            }
            if let i = days.firstIndex(where: { $0.kind == .today }) {
                Circle().fill(t.todayDot).frame(width: 4, height: 4)
                    .offset(x: x(i) + barWidth / 2 - 2, y: Self.top + 4)
                    .accessibilityHidden(true)
            }
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                if let label = d.label {
                    Text(label).font(.system(size: 10, weight: d.kind == .today ? .semibold : .regular))
                        .foregroundStyle(d.kind == .today ? t.todayDot : t.secondary)
                        .lineLimit(1).fixedSize()
                        .frame(width: slot, height: 13)
                        .offset(x: CGFloat(i) * slot, y: Self.top + 12)
                        .accessibilityHidden(true)
                }
            }
        }
        // Bars up to the 52 pt top, a 4 pt gap, the 4 pt today dot: 60 pt.
        .frame(width: Self.width, height: height, alignment: .topLeading)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.weekly ? "Daily use, one bar per day" : "Daily spend, one bar per workday")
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
    @Environment(\.palette) private var palette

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
        let t = Theme(scheme, palette)
        return HStack(spacing: 12) {
            if hasSpent || model.placeholder {
                SpectrumKey(theme: t)
            }
            if hasUnspent {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(t.unspent).frame(width: 8, height: 8)
                    Text(model.weekly ? "unused" : "unspent").lineLimit(1).fixedSize()
                }
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(t.secondary)
        .opacity(faded ? 0.45 : 1)
    }
}

/// The legend's color key: "under", the palette's spectrum, "over". Shared by the chart legends
/// and the Appearance preview, so they always match.
struct SpectrumKey: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 4) {
            Text("under").lineLimit(1).fixedSize()
            RoundedRectangle(cornerRadius: 2).fill(theme.spectrum).frame(width: 28, height: 8)
            Text("over").lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bar color runs from under the share to over it")
    }
}

/// Settings > Appearance preview: ten bars around the even-share line, colored by the same rule
/// as the real chart (`Heights.colorHeight` on the fixed color scale), at the popover chart's bar
/// width, 2 pt gap and 2 pt corners, with its even-share hairline and the real legend key below.
struct PalettePreview: View {
    let palette: PaletteScheme
    @Environment(\.colorScheme) private var scheme

    /// Spend as a share of the even share: well under (the first color in full), near, over,
    /// and 1.6x (the last color in full).
    static let ratios: [Double] = [0.08, 0.4, 0.75, 0.95, 1.05, 0.55, 1.25, 1.6, 0.85, 1.15]
    /// The popover's bar width for a 23-workday month.
    static let barWidth = (DaysChart.width - DaysChart.gap * 22) / 23
    static let top: CGFloat = 92
    static var width: CGFloat { CGFloat(ratios.count) * barWidth + CGFloat(ratios.count - 1) * DaysChart.gap }

    var body: some View {
        let t = Theme(scheme, palette)
        // As in the popover, the scale top is twice the even share, so the line sits at half.
        let line = Self.top / 2
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(t.secondary.opacity(0.22))
                    .frame(width: Self.width, height: 0.5)
                    .offset(y: -(line - 0.25))
                HStack(alignment: .bottom, spacing: DaysChart.gap) {
                    ForEach(Array(Self.ratios.enumerated()), id: \.offset) { _, r in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(t.bar(height: Heights.colorHeight(r, originalShare: 1), line: Heights.colorLine))
                            .frame(width: Self.barWidth, height: max(CGFloat(Heights.minimum), CGFloat(r / 2) * Self.top))
                    }
                }
            }
            .frame(width: Self.width, height: Self.top, alignment: .bottomLeading)
            SpectrumKey(theme: t)
                .font(.system(size: 10))
                .foregroundStyle(t.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the daily bars in these colors, from under the share to over it")
    }
}
