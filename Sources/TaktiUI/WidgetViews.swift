import PaceCore
import SwiftUI
import TaktiCore
import WidgetKit

/// The widgets' colors for one appearance and palette. When macOS draws widgets in one tint
/// (`flat`), only opacity shows, so unspent parts are the primary color at 20%.
struct WidgetColors {
    let dark: Bool
    let palette: PaletteScheme
    var flat = false

    var primary: Color { flat ? .primary : Color(Palette.primaryText(dark: dark)) }
    var secondary: Color { flat ? .primary.opacity(0.65) : Color(Palette.secondaryText(dark: dark)) }
    var unspent: Color { flat ? .primary.opacity(0.2) : Color(Palette.unspent(dark: dark)) }
    var track: Color { flat || !dark ? unspent : Color(hex: 0x3D3D3D) }
    var stripe: Color { flat ? .primary.opacity(0.35) : Color(Palette.carryStripe(dark: dark)) }
    func pace(_ s: PaceState) -> Color { flat ? .primary : Color(palette.pace(s, dark: dark)) }
    func paceText(_ s: PaceState) -> Color { flat ? .primary : Color(palette.paceText(s, dark: dark)) }
    func bar(_ height: Double) -> Color { flat ? .primary : Color(palette.bar(height: height, line: Heights.colorLine, dark: dark)) }
}

/// One Eevn widget (Figma, Widgets page): small is words only, medium adds the today bar, large
/// adds the month's chart.
public struct EevnWidgetView: View {
    public enum Size: String, CaseIterable, Sendable {
        case small, medium, large
        /// The comp's sizes, used by the snapshot harness; macOS gives the real one.
        public var points: CGSize {
            switch self {
            case .small: return CGSize(width: 170, height: 170)
            case .medium: return CGSize(width: 364, height: 170)
            case .large: return CGSize(width: 364, height: 382)
            }
        }
    }

    let content: WidgetContent
    let palette: PaletteScheme
    let size: Size
    let flat: Bool
    @Environment(\.colorScheme) private var scheme

    public init(content: WidgetContent, palette: PaletteScheme, size: Size, flat: Bool = false) {
        self.content = content
        self.palette = palette
        self.size = size
        self.flat = flat
    }

    /// The widget's background: the popover's in light, a step darker in dark.
    public static func background(dark: Bool) -> Color { Color(hex: dark ? 0x1E1E1E : 0xFCFCFC) }

    static let margin: CGFloat = 16

    public var body: some View {
        let c = WidgetColors(dark: scheme == .dark, palette: palette, flat: flat)
        Group {
            switch size {
            case .small: small(c)
            case .medium: medium(c)
            case .large: large(c)
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, Self.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    var spoken: String {
        var parts = [content.headline] + content.paceLines + content.noteLines
        if size == .large { parts.append(content.caption) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // MARK: Small

    func small(_ c: WidgetColors) -> some View {
        let (amount, rest) = content.amountAndRest
        // "of $54 • on pace" on two lines. With no pace words (a new month, first run), the note.
        let pace = content.paceLines.joined(separator: "\n").replacingOccurrences(of: " \u{2022} ", with: "\n")
            .replacingOccurrences(of: "of your week", with: "of week")
        let note = content.noteLines.joined(separator: "\n").replacingOccurrences(of: " \u{2022} ", with: "\n")
        return VStack(alignment: .leading, spacing: 0) {
            if let amount {
                Text(amount).font(DisplayFont.font(size: 34)).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(height: 41, alignment: .leading)
            }
            Text(rest).font(DisplayFont.font(size: 17)).lineLimit(amount == nil ? 2 : 1).minimumScaleFactor(0.7)
                .frame(minHeight: 20, alignment: .leading)
            Spacer(minLength: 4)
            Text(pace.isEmpty ? note : pace)
                .font(.system(size: 13))
                .foregroundStyle(pace.isEmpty ? c.secondary : c.paceText(content.pace))
                .lineSpacing(1)
                .minimumScaleFactor(0.85)
                .widgetAccentable()
        }
        .foregroundStyle(c.primary)
        .padding(.bottom, Self.margin)
    }

    // MARK: Medium and large

    func headline(_ c: WidgetColors) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(content.headline).font(DisplayFont.font(size: 28)).foregroundStyle(c.primary)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(height: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(content.paceLines, id: \.self) {
                    Text($0).foregroundStyle(c.paceText(content.pace)).frame(height: 16).widgetAccentable()
                }
                ForEach(content.noteLines, id: \.self) {
                    Text($0).foregroundStyle(c.secondary).frame(height: 16)
                }
            }
            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    func medium(_ c: WidgetColors) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            headline(c)
            Spacer(minLength: 0)
            if !content.firstRun { todayBar(c, thickness: 12, over: 3, label: 2).frame(height: 31) }
        }
        .padding(.bottom, 25)
    }

    func large(_ c: WidgetColors) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            headline(c)
            if !content.firstRun {
                todayBar(c, thickness: 4, over: 3, label: 2).frame(height: 23)
                    .padding(.top, 15)
            }
            Spacer(minLength: weekly ? 8 : 0)
            Text(content.caption).font(.system(size: 12)).foregroundStyle(c.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(height: 15)
                .opacity(content.stale ? 0.75 : 1)
            // A week's eight bars use the room a month's chart leaves empty.
            if weekly {
                chart(c).frame(minHeight: 100, idealHeight: 216, maxHeight: 216).layoutPriority(1).padding(.top, 10)
            } else {
                chart(c).frame(height: 134).padding(.top, 10)
            }
        }
        .padding(.bottom, weekly ? 16 : 18)
    }

    /// Spend over today's allowance, with the now tick `over` points past the track on both
    /// sides and its time `label` points below the tick.
    func todayBar(_ c: WidgetColors, thickness: CGFloat, over: CGFloat, label: CGFloat) -> some View {
        GeometryReader { g in
            let w = g.size.width
            let fill = CGFloat(content.todayFill) * w
            let end: CGFloat = fill >= w - 0.5 ? 2 : 0
            ZStack(alignment: .topLeading) {
                Group {
                    RoundedRectangle(cornerRadius: 2).fill(c.track).frame(width: w, height: thickness)
                    UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2,
                                           bottomTrailingRadius: end, topTrailingRadius: end)
                        .fill(c.pace(content.pace)).frame(width: max(0, fill), height: thickness)
                        .widgetAccentable()
                }
                .offset(y: over)
                if let m = content.tick {
                    let x = TodayBarLayout.tickX(fraction: m, width: w)
                    Rectangle().fill(c.primary).frame(width: 2, height: thickness + 2 * over).offset(x: x)
                    if let t = content.tickLabel {
                        Text(t).font(.system(size: 9)).foregroundStyle(c.primary).fixedSize()
                            .frame(width: TodayBarLayout.labelWidth, height: 11)
                            .offset(x: TodayBarLayout.labelX(tickX: x, width: w), y: thickness + 2 * over + label)
                    }
                }
            }
        }
        .opacity(content.stale ? 0.45 : 1)
    }

    // MARK: Month chart

    /// A week of a weekly limit, with its weekdays under the bars.
    var weekly: Bool { content.days.first?.label != nil }
    static let gap: CGFloat = 3
    /// The weekdays' line and its distance from the bars.
    static let labelHeight: CGFloat = 13
    static let labelGap: CGFloat = 12
    /// From the bars to the today dot, and the dot's size.
    static let dotGap: CGFloat = 4
    static let dot: CGFloat = 4

    func chart(_ c: WidgetColors) -> some View {
        GeometryReader { g in
            let n = CGFloat(max(1, content.days.count))
            let slot = weekly ? g.size.width / n : (g.size.width - Self.gap * (n - 1)) / n + Self.gap
            let w = weekly ? min(26, slot - Self.gap) : slot - Self.gap
            let inset = weekly ? (slot - w) / 2 : 0
            let h = g.size.height - (weekly ? Self.labelGap + Self.labelHeight : Self.dotGap + Self.dot)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(content.lineInFront ? Color(hex: scheme == .dark ? 0x9E9E9E : 0x737373) : c.secondary.opacity(0.22))
                    .frame(width: g.size.width, height: content.lineInFront ? 1 : 0.5)
                    .offset(y: h * (1 - CGFloat(content.line)))
                    .zIndex(content.lineInFront ? 1 : 0)
                ForEach(Array(content.days.enumerated()), id: \.offset) { i, d in
                    bar(d, c, h)
                        .frame(width: w, height: h, alignment: .bottom)
                        .opacity(d.faded == true ? 0.3 : 1)
                        .offset(x: CGFloat(i) * slot + inset)
                    if let label = d.label {
                        Text(label).font(.system(size: 10, weight: d.kind == "today" ? .semibold : .regular))
                            .foregroundStyle(d.kind == "today" ? c.primary : c.secondary)
                            .lineLimit(1).fixedSize()
                            .frame(width: slot, height: Self.labelHeight)
                            .offset(x: CGFloat(i) * slot, y: h + Self.labelGap)
                    }
                }
                if let i = content.days.firstIndex(where: { $0.kind == "today" }) {
                    Circle().fill(c.primary).frame(width: Self.dot, height: Self.dot)
                        .offset(x: CGFloat(i) * slot + inset + w / 2 - Self.dot / 2, y: h + Self.dotGap)
                }
            }
        }
        .opacity(content.stale ? 0.45 : 1)
    }

    @ViewBuilder func bar(_ d: WidgetContent.Day, _ c: WidgetColors, _ h: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        let full = max(d.empty ? 1 : 2, CGFloat(d.height) * h)
        if d.kind == "past" {
            shape.fill(c.bar(d.colorHeight)).frame(height: full).widgetAccentable()
        } else if d.kind == "today" {
            let share = CGFloat(d.share) * h, fill = CGFloat(d.fill) * h
            ZStack(alignment: .bottom) {
                c.unspent
                if full > share + 0.01 && fill < full - 0.01 {
                    // The carried-over part above the plan share.
                    DiagonalStripes(spacing: 4.5).stroke(c.stripe, lineWidth: 1.5).clipped()
                        .frame(height: max(0, full - share))
                        .frame(height: full, alignment: .top)
                }
                c.pace(content.pace).frame(height: min(fill, full)).widgetAccentable()
            }
            .frame(height: full)
            .clipShape(shape)
        } else {
            shape.fill(c.unspent).frame(height: full)
        }
    }
}
