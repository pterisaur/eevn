import AppKit
import TaktiCore
import PaceCore
import SwiftUI
import UniformTypeIdentifiers

/// Where a day off comes from. Colors follow the "Settings and days off" comps.
enum DayOffSource: Equatable {
    case holiday(String)
    case added(String?)
    case calendar(String)
    case file
    case working(String)
    /// A half day: its title and the kind of its source (1 added in Eevn, 2 calendar).
    case half(String, Int)

    var title: String {
        switch self {
        case .holiday(let n): return n
        case .added(let l): return l ?? "Day off"
        case .calendar(let t): return t
        case .file: return "Day off"
        case .working: return "Working"
        case .half(let t, _): return t
        }
    }

    var kind: Int {
        switch self {
        case .holiday: return 0
        case .added: return 1
        case .calendar, .file: return 2
        case .working: return 3
        case .half(_, let k): return k
        }
    }

    func color(_ dark: Bool) -> Color {
        switch self {
        case .holiday: return DayOffColors.holiday(dark)
        case .added: return DayOffColors.added(dark)
        case .calendar, .file: return DayOffColors.calendar(dark)
        case .half(_, let k): return k == 1 ? DayOffColors.added(dark) : DayOffColors.calendar(dark)
        case .working: return .secondary
        }
    }
}

enum DayOffColors {
    static func holiday(_ dark: Bool) -> Color { Color(hex: dark ? 0x3CC79A : 0x12A27A) }
    static func added(_ dark: Bool) -> Color { Color(hex: dark ? 0x9B87F5 : 0x6E56CF) }
    static func calendar(_ dark: Bool) -> Color { Color(hex: dark ? 0x5AA2FF : 0x2F7DE1) }
    /// Panel colors from the Days off comps.
    /// The side column is the group color and its cards the window color (the reverse of
    /// Settings' boxes), so the cards read as raised on both modes.
    static func inspector(_ dark: Bool) -> Color { WindowColors.group(dark) }
    static func card(_ dark: Bool) -> Color { WindowColors.window(dark) }
    static func cardStroke(_ dark: Bool) -> Color { Color(hex: dark ? 0x3A3A3C : 0xDCDCDC) }
    static func warnFill(_ dark: Bool) -> Color { Color(hex: dark ? 0x3D2E1A : 0xFBEBD0) }
    static func warnText(_ dark: Bool) -> Color { Color(hex: dark ? 0xF5B35A : 0x8A4D00) }
}

/// The small mark before a day-off label: diamond (holiday), square (added in Eevn),
/// circle (from a calendar), dashed outline (working anyway).
struct SourceMark: View {
    let kind: Int
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        switch kind {
        case 0: Rectangle().fill(color).frame(width: size * 0.8, height: size * 0.8).rotationEffect(.degrees(45)).frame(width: size, height: size)
        case 1: RoundedRectangle(cornerRadius: 1).fill(color).frame(width: size, height: size)
        case 2: Circle().fill(color).frame(width: size, height: size)
        default: RoundedRectangle(cornerRadius: 2).strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: [2, 1.5])).frame(width: size + 7, height: size)
        }
    }
}

// MARK: - Days off tab

struct DaysOffView: View {
    @ObservedObject var model: AppModel
    /// Space above the content for a transparent title bar (the Settings window passes its
    /// title strip, so the side column still runs to the top edge).
    var topInset: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @State private var month: Date = Clock.now()
    @State private var selected: String?
    @State private var rangeFrom: String?
    @State private var rangeTo: String?
    @State private var dragStart: String?
    @State private var rangeHalf: Bool

    init(model: AppModel, selected: String? = nil, rangeFrom: String? = nil, rangeTo: String? = nil, rangeHalf: Bool = false, topInset: CGFloat = 0) {
        self.model = model; self.topInset = topInset
        _selected = State(initialValue: selected)
        _rangeFrom = State(initialValue: rangeFrom)
        _rangeTo = State(initialValue: rangeTo)
        _rangeHalf = State(initialValue: rangeHalf)
    }

    /// When a half day's work ends: the midpoint of work hours ("12:30 PM").
    static func halfEnd(_ s: TaktiCore.Settings) -> String {
        Fmt.hour(s.hours.start + (s.hours.end - s.hours.start) / 2)
    }

    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = WorkCalendar.denver // dates are calendar days; the zone only has to be fixed
        return c
    }

    static func iso(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func date(_ iso: String) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    var today: String {
        var c = Self.cal
        c.timeZone = model.settings.timeZone
        let d = c.dateComponents([.year, .month, .day], from: Clock.now())
        return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }

    var body: some View {
        HStack(spacing: 0) {
            DaysOffMonth(model: model, month: $month, selected: $selected, rangeFrom: $rangeFrom, rangeTo: $rangeTo,
                         dragStart: $dragStart, today: today, rangeHalf: $rangeHalf)
                .padding(.horizontal, 20)
                .padding(.top, 18 + topInset)
                .padding(.bottom, 18)
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            ScrollView {
                DaysOffSide(model: model, selected: $selected, rangeFrom: $rangeFrom, rangeTo: $rangeTo, rangeHalf: $rangeHalf, today: today)
                    .padding(.horizontal, 16)
                    .padding(.top, 18 + topInset)
                    .padding(.bottom, 18)
                    .font(.system(size: 12))
                    .controlSize(.small)
            }
            .frame(width: 280)
            .background(DayOffColors.inspector(scheme == .dark))
        }
    }
}

/// What each date is, from every source, worked out once per render.
struct DayFacts {
    let added: Set<String>
    let labels: [String: String]
    let removed: Set<String>
    let holidays: [String: String]
    let calendar: [String: [String]]
    let file: Set<String>
    /// Half days set in Eevn, and days whose calendar events are titled "half day".
    let half: Set<String>
    let calendarHalf: Set<String>
    let daysOff: DaysOff
    let regularDaysOff: Set<Int>

    @MainActor init(model: AppModel) {
        let s = model.settings
        added = s.daysOff.added
        labels = s.dayOffLabels
        removed = s.daysOff.removed
        holidays = model.holidayNames
        calendar = model.calendarDaysOff
        file = s.importedDaysOff()
        half = s.daysOff.half
        calendarHalf = model.engine.calendarHalfDays()
        daysOff = s.daysOff
        regularDaysOff = s.regularDaysOffSet
    }

    /// The date's one winner (see DayWinner): holiday, calendar, file, then added in Eevn.
    func winner(_ iso: String) -> DayWinner? {
        DayWinner.resolve(iso, holidays: holidays, calendar: calendar, calendarHalf: calendarHalf,
                          file: file, daysOff: daysOff, labels: labels, regularDaysOff: regularDaysOff)
    }

    func source(_ iso: String) -> DayOffSource? {
        guard let w = winner(iso) else { return nil }
        let src: DayOffSource
        switch w.kind {
        case .holiday: src = .holiday(w.label)
        case .calendar: src = .calendar(Self.short(w.label))
        case .calendarHalf: src = .half(Self.short(w.label), 2)
        case .file: src = .file
        case .added: src = .added(labels[iso])
        case .addedHalf: src = .half(w.label, 1)
        }
        return w.worked ? .working(src.title) : src
    }

    /// Added in Eevn, whole or half (whether or not it is the winner).
    func hasAdded(_ iso: String) -> Bool { added.contains(iso) || half.contains(iso) }

    /// "PTO (Work)" shows as "PTO" in the cell; the card names the calendar.
    static func short(_ label: String) -> String {
        guard let i = label.range(of: " (", options: .backwards) else { return label }
        return String(label[..<i.lowerBound])
    }

    func isOff(_ iso: String, weekend: Bool) -> Bool {
        guard !weekend, let s = source(iso) else { return false }
        if case .working = s { return false }
        if case .half = s { return false }
        return true
    }

    func isHalf(_ iso: String) -> Bool {
        if case .half = source(iso) { return true }
        return false
    }
}

// MARK: Month grid

struct DaysOffMonth: View {
    @ObservedObject var model: AppModel
    @Binding var month: Date
    @Binding var selected: String?
    @Binding var rangeFrom: String?
    @Binding var rangeTo: String?
    @Binding var dragStart: String?
    let today: String
    @Binding var rangeHalf: Bool
    @Environment(\.colorScheme) private var scheme

    static let rowHeight: CGFloat = 64

    var cal: Calendar { DaysOffView.cal }
    /// The first column: the "Week starts on" setting (Sunday unless set).
    var weekStart: Int { model.settings.weekStart }
    /// The last column, the day before the week start.
    var weekEnd: Int { (weekStart + 5) % 7 + 1 }

    /// Whole weeks (from the week start) covering the month, with the neighbors' days greyed.
    var weeks: [[Date]] {
        let start = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let count = cal.range(of: .day, in: .month, for: start)!.count
        let lead = Weekdays.lead(firstOfMonth: cal.component(.weekday, from: start), weekStart: weekStart)
        let first = cal.date(byAdding: .day, value: -lead, to: start)!
        let cells = Int(ceil(Double(lead + count) / 7)) * 7
        let all = (0..<cells).map { cal.date(byAdding: .day, value: $0, to: first)! }
        return stride(from: 0, to: all.count, by: 7).map { Array(all[$0..<$0 + 7]) }
    }

    func inMonth(_ d: Date) -> Bool { cal.component(.month, from: d) == cal.component(.month, from: month) }
    /// One of the regular days off (Saturday and Sunday unless set).
    func isWeekend(_ d: Date) -> Bool { model.settings.regularDaysOffSet.contains(cal.component(.weekday, from: d)) }

    var title: String {
        let f = DateFormatter()
        f.timeZone = cal.timeZone
        f.dateFormat = "MMMM yyyy"
        return f.string(from: month)
    }

    /// Workdays and days off in the month; a half day counts half to each.
    var counts: (workdays: Double, off: Double) {
        let facts = DayFacts(model: model)
        var w = 0.0, o = 0.0
        for d in weeks.joined() where inMonth(d) && !isWeekend(d) {
            let key = DaysOffView.iso(d)
            if facts.isHalf(key) { w += 0.5; o += 0.5 } else if facts.isOff(key, weekend: false) { o += 1 } else { w += 1 }
        }
        return (w, o)
    }

    var inRange: Set<String> {
        guard let a = rangeFrom, let b = rangeTo else { return [] }
        return Set(WorkCalendar.dates(from: min(a, b), through: max(a, b)))
    }

    var body: some View {
        let facts = DayFacts(model: model)
        let dark = scheme == .dark
        let c = counts
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 20, weight: .semibold))
                Text("\(Rounded.workdaysLeft(c.workdays)) workdays this month \u{2022} \(Rounded.workdaysLeft(c.off)) day\(c.off == 1 ? "" : "s") off")
                    .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    navButton(.left, -1, "Previous month")
                    Button("Today") { month = Clock.now(); selected = nil; rangeFrom = nil; rangeTo = nil }
                        .buttonStyle(OutlineButtonStyle())
                    navButton(.right, 1, "Next month")
                }
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Weekdays.ordered(from: weekStart).map { Weekdays.short[$0 - 1] }, id: \.self) {
                        Text($0).font(.system(size: 11)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).padding(.bottom, 4)
                    }
                }
                GeometryReader { geo in
                    let cw = geo.size.width / 7
                    VStack(spacing: 0) {
                        ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                            HStack(spacing: 0) {
                                ForEach(week, id: \.self) { d in
                                    cell(d, facts: facts, dark: dark, cw: cw).frame(width: cw, height: Self.rowHeight)
                                }
                            }
                        }
                    }
                    .overlay(alignment: .topLeading) { rangeOutline(cw: cw) }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 6).onChanged { v in
                        guard let a = day(at: v.startLocation, cw: cw), let b = day(at: v.location, cw: cw) else { return }
                        if dragStart == nil { dragStart = a }
                        rangeFrom = min(a, b); rangeTo = max(a, b); selected = nil
                    }.onEnded { _ in dragStart = nil })
                }
                .frame(height: CGFloat(weeks.count) * Self.rowHeight)
                .overlay(Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
            }
            legend
            Text("Click a day to add or change it. Shift-click or drag to choose a range.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    func day(at p: CGPoint, cw: CGFloat) -> String? {
        let col = Int(p.x / cw), row = Int(p.y / Self.rowHeight)
        let w = weeks
        guard row >= 0, row < w.count, col >= 0, col < 7 else { return nil }
        return DaysOffView.iso(w[row][col])
    }

    /// One outline around the chosen range, per week row.
    func rangeOutline(cw: CGFloat) -> some View {
        let r = inRange
        return ZStack(alignment: .topLeading) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { row, week in
                let cols = week.indices.filter { r.contains(DaysOffView.iso(week[$0])) }
                if let lo = cols.min(), let hi = cols.max() {
                    RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary.opacity(0.85), lineWidth: 2)
                        .frame(width: CGFloat(hi - lo + 1) * cw, height: Self.rowHeight)
                        .offset(x: CGFloat(lo) * cw, y: CGFloat(row) * Self.rowHeight)
                }
            }
        }
        .allowsHitTesting(false)
    }

    func navButton(_ dir: Caret.Direction, _ by: Int, _ label: String) -> some View {
        Button {
            month = cal.date(byAdding: .month, value: by, to: month) ?? month
        } label: {
            Caret(direction: dir).fill(Color.secondary).frame(width: 4, height: 8).frame(width: 4, height: 15)
        }
        .buttonStyle(OutlineButtonStyle())
        .accessibilityLabel(label)
    }

    func cell(_ d: Date, facts: DayFacts, dark: Bool, cw: CGFloat) -> some View {
        let key = DaysOffView.iso(d)
        let weekend = isWeekend(d)
        let src = facts.source(key)
        let prev = DaysOffView.iso(cal.date(byAdding: .day, value: -1, to: d)!)
        let next = DaysOffView.iso(cal.date(byAdding: .day, value: 1, to: d)!)
        let half = facts.isHalf(key)
        let joinsPrev = !half && !facts.isHalf(prev) && src != nil && facts.source(prev) == src && cal.component(.weekday, from: d) != weekStart
        let joinsNext = !half && !facts.isHalf(next) && src != nil && facts.source(next) == src && cal.component(.weekday, from: d) != weekEnd
        let outside = !inMonth(d)
        let isSelected = selected == key && rangeFrom == nil
        let ranged = inRange.contains(key)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(weekend || ranged ? Color.primary.opacity(dark ? 0.08 : 0.06) : Color.clear)
            Rectangle().strokeBorder(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 0.5)
            VStack(alignment: .leading, spacing: 0) {
                dayNumber(d, key: key, outside: outside)
                Spacer(minLength: 0)
                if let src, !joinsPrev {
                    HStack(spacing: 3) {
                        SourceMark(kind: src.kind, color: src.kind == 3 ? .secondary : src.color(dark), size: 6)
                        Text(src.title).font(.system(size: 10)).lineLimit(1).truncationMode(.tail)
                    }
                    .foregroundStyle(outside ? Color.secondary.opacity(0.7) : Color.primary)
                    .opacity(outside ? 0.6 : 1)
                    .padding(.horizontal, 4)
                    .help(src.title)
                }
                // A half day's bar covers the first half of the day, as in the comps; so does
                // the last day of a range whose last day is a half day.
                let preview = ranged && src == nil
                let wd = cal.component(.weekday, from: d)
                let previewPrev = preview && wd != weekStart && inRange.contains(prev) && facts.source(prev) == nil
                let previewNext = preview && wd != weekEnd && inRange.contains(next) && facts.source(next) == nil
                    && !(rangeHalf && next == inRange.max())
                bar(src, dark: dark, joinsPrev: preview ? previewPrev : joinsPrev, joinsNext: preview ? previewNext : joinsNext,
                    outside: outside, preview: preview)
                    .padding(.trailing, half || (ranged && rangeHalf && key == inRange.max()) ? cw / 2 : 0)
                    .padding(.top, 3)
                    .padding(.bottom, 4)
            }
            .padding(.top, 5)
            if isSelected {
                Rectangle().strokeBorder(Color.primary.opacity(0.85), lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .hoverFill(Rectangle(), id: key)
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.shift), let a = selected ?? rangeFrom {
                rangeFrom = min(a, key); rangeTo = max(a, key); selected = nil
            } else {
                selected = key; rangeFrom = nil; rangeTo = nil; rangeHalf = false
                if outside { month = d }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Fmt.day(key))\(src.map { ", \($0.title)\(half ? ", half day" : "")" } ?? (weekend ? ", \(model.settings.regularDayOffWord.lowercased())" : ""))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    func dayNumber(_ d: Date, key: String, outside: Bool) -> some View {
        let n = Text("\(cal.component(.day, from: d))").font(.system(size: 12, weight: key == today ? .semibold : .medium)).monospacedDigit()
        return Group {
            if key == today {
                n.foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .frame(width: 20, height: 20).background(Circle().fill(Color.primary))
                    .padding(.leading, 3).padding(.top, -3)
            } else {
                n.foregroundStyle(outside ? Color.secondary.opacity(0.6) : Color.primary).padding(.leading, 8)
            }
        }
    }

    @ViewBuilder
    func bar(_ src: DayOffSource?, dark: Bool, joinsPrev: Bool, joinsNext: Bool, outside: Bool, preview: Bool) -> some View {
        let r: CGFloat = 2
        if let src {
            let shape = UnevenRoundedRectangle(topLeadingRadius: joinsPrev ? 0 : r, bottomLeadingRadius: joinsPrev ? 0 : r,
                                               bottomTrailingRadius: joinsNext ? 0 : r, topTrailingRadius: joinsNext ? 0 : r)
            Group {
                if src.kind == 3 {
                    shape.strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    shape.fill(src.color(dark)).opacity(outside ? 0.5 : 1)
                }
            }
            .frame(height: 4)
            .padding(.leading, joinsPrev ? 0 : 3)
            .padding(.trailing, joinsNext ? 0 : 3)
        } else if preview {
            UnevenRoundedRectangle(topLeadingRadius: joinsPrev ? 0 : r, bottomLeadingRadius: joinsPrev ? 0 : r,
                                   bottomTrailingRadius: joinsNext ? 0 : r, topTrailingRadius: joinsNext ? 0 : r)
                .fill(DayOffColors.added(dark).opacity(0.45)).frame(height: 4)
                .padding(.leading, joinsPrev ? 0 : 3).padding(.trailing, joinsNext ? 0 : 3)
        } else {
            Color.clear.frame(height: 4)
        }
    }

    var legend: some View {
        let dark = scheme == .dark
        let noAccess = model.calendarAuth != .granted && model.feeds.isEmpty
        return HStack(spacing: 14) {
            HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.08)).frame(width: 10, height: 10); Text(model.settings.regularDayOffWord) }
            HStack(spacing: 5) { SourceMark(kind: 0, color: DayOffColors.holiday(dark)); Text("Public holiday") }
            HStack(spacing: 5) { SourceMark(kind: 1, color: DayOffColors.added(dark)); Text("Added in Eevn") }
            HStack(spacing: 5) {
                SourceMark(kind: 2, color: noAccess ? .secondary : DayOffColors.calendar(dark))
                Text(noAccess ? "Calendar (no access)" : "From calendar")
            }
            HStack(spacing: 5) { SourceMark(kind: 3, color: .secondary); Text("Working anyway") }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: Side panel

struct DaysOffSide: View {
    @ObservedObject var model: AppModel
    @Binding var selected: String?
    @Binding var rangeFrom: String?
    @Binding var rangeTo: String?
    @Binding var rangeHalf: Bool
    let today: String
    @Environment(\.colorScheme) private var scheme
    @State private var otherSources = false
    @State private var allCalendars = false
    @State private var adding: CalendarFeed.Role?
    @State private var newWord: String?
    @State private var icsMatch = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card
            label("Calendars")
            calendarsCard
            label("Event words")
            boxed(keywordsBlock)
            syncFooter
            DisclosureGroup(isExpanded: $otherSources) {
                otherSourcesBody.padding(.top, 6)
            } label: {
                Text("Other sources (file imports)").font(.system(size: 12))
            }
        }
        .font(.system(size: 12))
    }

    // MARK: Card

    @ViewBuilder
    var card: some View {
        Group {
            if let a = rangeFrom, let b = rangeTo {
                RangeCard(model: model, from: a, to: b, lastHalf: $rangeHalf) { rangeFrom = nil; rangeTo = nil; rangeHalf = false } onChange: { rangeFrom = $0; rangeTo = $1 }
            } else {
                DayCard(model: model, day: selected ?? today, isToday: (selected ?? today) == today)
            }
        }
        .modifier(SideCard())
    }

    /// A section label above a card: 12 pt semibold, secondary, with 8 pt above it.
    func label(_ t: String) -> some View {
        Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.top, 8)
    }

    func boxed<C: View>(_ c: C) -> some View { c.modifier(SideCard()) }

    // MARK: Calendars

    @ViewBuilder var calendarsCard: some View {
        switch model.calendarAuth {
        case .granted: boxed(grantedBody)
        case .denied where model.lastCalendarSync != nil || model.engine.calendarDaysCache() != nil:
            deniedBanner
            boxed(grantedBody)
        default: boxed(firstRunBody)
        }
    }

    /// Below the cards: when calendars last synced and how many days off they gave this
    /// cycle, with Sync now.
    var syncFooter: some View {
        HStack(alignment: .center, spacing: 8) {
            syncLine.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if model.calendarAuth == .granted || !model.feeds.isEmpty {
                Button(model.syncingCalendars ? "Syncing\u{2026}" : "Sync now") { model.syncNow() }
                    .buttonStyle(OutlineButtonStyle()).disabled(model.syncingCalendars)
            }
        }
        .padding(.top, 8)
    }

    var firstRunBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Eevn can\u{2019}t see your calendars yet. With access, it finds all-day events like \u{201C}OOO\u{201D} or \u{201C}PTO\u{201D} and marks those days off for you. It only reads; it never changes your calendars.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.calendarAuth == .denied {
                Button("Open System Settings") { openPrivacySettings() }.buttonStyle(FilledButtonStyle()).controlSize(.small)
            } else {
                Button("Grant calendar access") { model.grantCalendarAccess() }.buttonStyle(FilledButtonStyle()).controlSize(.small)
            }
            Text("Uses the calendars in the macOS Calendar app, including Google or Exchange accounts added there.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            holidaysRow
            feedList
            addFeedLink(.daysOff)
        }
    }

    var deniedBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Couldn\u{2019}t read your calendars: calendar access was turned off in System Settings. Showing the days found at \(model.lastCalendarSync.map { Fmt.clockAMPM($0, tz: TimeZone.current) } ?? "the last sync").")
                .foregroundStyle(DayOffColors.warnText(scheme == .dark)).fixedSize(horizontal: false, vertical: true)
            Button("Open System Settings") { openPrivacySettings() }.buttonStyle(OutlineButtonStyle())
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(DayOffColors.warnFill(scheme == .dark)))
    }

    var grantedBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            holidaysRow
            ForEach(shownCalendars) { c in
                Toggle(isOn: Binding(get: { model.daysOffCalendarIDs.contains(c.id) }, set: { model.setReadsDaysOff(c.id, $0) })) {
                    HStack(spacing: 6) {
                        Text(c.title)
                        Text(c.account).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                .toggleStyle(.checkbox)
            }
            if calendarList.count > Self.compactLimit {
                Button(allCalendars ? "Show only calendars read" : "Choose from all \(calendarList.count) calendars\u{2026}") {
                    allCalendars.toggle()
                }
                .buttonStyle(HoverLinkStyle()).font(.system(size: 12))
            }
            feedList
            addFeedLink(.daysOff)
        }
    }

    static let compactLimit = 6

    var calendarList: [AppModel.CalendarChoice] { model.calendars.filter { !$0.isHolidays } }

    /// All calendars when there are few (as in the comp); otherwise only the ones read,
    /// until "Choose from all" is opened.
    var shownCalendars: [AppModel.CalendarChoice] {
        let all = calendarList
        if all.count <= Self.compactLimit || allCalendars { return all }
        return all.filter { model.daysOffCalendarIDs.contains($0.id) }
    }

    var holidaysRow: some View {
        HStack(spacing: 8) {
            Text("Public holidays").lineLimit(1).fixedSize()
            Picker("", selection: Binding(get: { currentHolidayChoice }, set: { v in
                if v == "add-url" { adding = .holidays } else { model.setHolidayCalendar(v) }
            })) {
                ForEach(model.calendars.filter(\.isHolidays)) { c in Text(c.title).tag(c.id) }
                ForEach(model.feeds.filter { $0.role == .holidays }) { f in Text(f.name).tag("feed:\(f.id)") }
                Text("None").tag("none")
                Divider()
                Text("Add calendar by URL\u{2026}").tag("add-url")
            }
            .labelsHidden()
            .popover(isPresented: addingBinding(.holidays), arrowEdge: .bottom) { addFeedPopover(.holidays) }
            .fixedSize()
            .controlSize(.small)
            Text(holidaySourceNote).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    var currentHolidayChoice: String {
        let s = model.settings
        if s.holidayCalendarID == "none" { return "none" }
        if let id = s.holidayCalendarID, id.hasPrefix("feed:"), model.feeds.contains(where: { "feed:\($0.id)" == id }) { return id }
        if let id = s.holidayCalendarID, model.calendars.contains(where: { $0.id == id }) { return id }
        return model.calendars.first(where: \.isHolidays)?.id ?? "none"
    }

    var holidaySourceNote: String {
        let c = currentHolidayChoice
        if c == "none" { return "" }
        if c.hasPrefix("feed:") { return "By URL" }
        return model.calendars.first { $0.id == c }?.account ?? ""
    }

    /// Calendars added by URL: name, role, last sync and last error.
    var feedList: some View {
        ForEach(model.feeds.filter { $0.role == .daysOff } + model.feeds.filter { $0.role == .holidays }) { f in
            FeedRow(feed: f, status: feedStatus(f), model: model)
        }
    }

    func feedStatus(_ f: CalendarFeed) -> String {
        let synced = f.lastSyncAt.map { "synced \(Fmt.age(Clock.now().timeIntervalSince($0)))" } ?? "not synced yet"
        if let e = f.lastError { return "\(synced.capitalizedFirst). Last try failed: \(e)" }
        let extra = f.unsupportedRules > 0 ? " \u{2022} \(f.unsupportedRules) repeating event\(f.unsupportedRules == 1 ? "" : "s") read as one day" : ""
        return "By URL \u{2022} \(synced)\(extra)"
    }

    func addFeedLink(_ role: CalendarFeed.Role) -> some View {
        Button("+ Add calendar by URL\u{2026}") { adding = role }
            .buttonStyle(HoverLinkStyle())
            .font(.system(size: 12))
            .popover(isPresented: addingBinding(role), arrowEdge: .bottom) { addFeedPopover(role) }
    }

    /// The "Add calendar by URL" form opens as a popover anchored to what opened it: the link
    /// (days off) or the Public holidays menu (holidays).
    func addingBinding(_ role: CalendarFeed.Role) -> Binding<Bool> {
        Binding(get: { adding == role }, set: { if !$0 { adding = nil } })
    }

    func addFeedPopover(_ role: CalendarFeed.Role) -> some View {
        AddFeedForm(model: model, role: role) { adding = nil }.frame(width: 340)
    }

    var keywordsBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Counts all-day or multi-day events titled with:").foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(model.settings.dayOffKeywords, id: \.self) { w in
                    HStack(spacing: 4) {
                        Text(w)
                        Button {
                            model.setKeywords(model.settings.dayOffKeywords.filter { $0 != w }, "day-off word removed: \(w)")
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                                .frame(width: 12, height: 12).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .hoverFill(Circle())
                        .accessibilityLabel("Remove \(w)")
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                }
                if let w = newWord {
                    TextField("Word", text: Binding(get: { w }, set: { newWord = $0 }))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11)).frame(width: 110)
                        .onSubmit {
                            let t = (newWord ?? "").trimmingCharacters(in: .whitespaces)
                            if !t.isEmpty, !model.settings.dayOffKeywords.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
                                model.setKeywords(model.settings.dayOffKeywords + [t], "day-off word added: \(t)")
                            }
                            newWord = nil
                        }
                } else {
                    Button("+ Add word") { newWord = "" }
                        .buttonStyle(.plain)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])))
                        .contentShape(Capsule())
                        .hoverFill(Capsule())
                }
            }
        }
    }

    var syncLine: some View {
        let found = foundThisCycle
        let when = model.lastCalendarSync.map { Fmt.age(Clock.now().timeIntervalSince($0)) } ?? "not yet"
        let err = model.calendarAuth == .denied
        return Text("Last synced \(err ? (model.lastCalendarSync.map { Fmt.clockAMPM($0, tz: TimeZone.current) } ?? "never") : when) \u{2022} \(found) day\(found == 1 ? "" : "s") off found this cycle")
            .font(.system(size: 11))
            .foregroundStyle(err ? DayOffColors.warnText(scheme == .dark) : .secondary)
    }

    /// Weekdays off from calendars (keyword events and holidays) in the current cycle.
    var foundThisCycle: Int {
        let facts = DayFacts(model: model)
        let first = model.status.plan.map { _ in String(today.prefix(7)) + "-01" } ?? String(today.prefix(7)) + "-01"
        let days = Set(facts.calendar.keys).union(facts.holidays.keys).filter { $0 >= first && $0.prefix(7) == today.prefix(7) }
        return days.filter { facts.isOff($0, weekend: model.settings.isRegularDayOff($0) || DaysOffView.date($0) == nil) }.count
    }

    // MARK: Other sources

    var otherSourcesBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let f = model.settings.noWorkDaysFile {
                VStack(alignment: .leading, spacing: 2) {
                    Text("No-work-days file")
                    Text((f as NSString).abbreviatingWithTildeInPath).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            TextField("Only events titled with", text: $icsMatch, prompt: Text("Any title")).textFieldStyle(.roundedBorder)
            Button("Import .ics file\u{2026}") { pickICS() }.controlSize(.small)
            Text("Imports all-day events as days off, once. Your no-work-days file still applies.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    func pickICS() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.importICS(url, match: icsMatch.isEmpty ? nil : icsMatch)
    }

    func openPrivacySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
    }
}

// MARK: Cards

struct DayCard: View {
    @ObservedObject var model: AppModel
    let day: String
    let isToday: Bool
    @Environment(\.colorScheme) private var scheme

    var weekend: Bool { model.settings.isRegularDayOff(day) }

    var heading: String {
        guard let d = DaysOffView.date(day) else { return day }
        let f = DateFormatter()
        f.timeZone = DaysOffView.cal.timeZone
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: d) + (isToday ? " \u{2022} today" : "")
    }

    var body: some View {
        let facts = DayFacts(model: model)
        let src = facts.source(day)
        let dark = scheme == .dark
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let src { SourceMark(kind: src.kind, color: src.kind == 3 ? .secondary : src.color(dark), size: 8) }
                Text(heading).font(.system(size: 13, weight: .semibold))
            }
            if weekend {
                Text(model.settings.regularDaysOffSet == WorkCalendar.weekend
                     ? "Weekend. Weekends are never workdays."
                     : "Regular day off. Regular days off are \(model.settings.onWeeklyPlan ? "skipped" : "never workdays").").foregroundStyle(.secondary)
            } else if let src {
                switch src {
                case .added(let l):
                    Text(l ?? "Day off").font(.system(size: 12))
                    Text("Source: added in Eevn").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Remove this day off") { removeAdded() }
                        Button("Make it a half day") { model.change("half day: \(day)") { $0.daysOff.addHalf(day) } }
                    }
                    .buttonStyle(OutlineButtonStyle())
                case .half(let t, let kind):
                    Text(t).font(.system(size: 12))
                    Text("Half day, off after \(DaysOffView.halfEnd(model.settings)). " + (kind == 1 ? "Source: added in Eevn" : sourceLine(facts)))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if kind == 1 {
                        HStack(spacing: 8) {
                            Button("Take the whole day off") { model.change("day off added: \(day)") { $0.daysOff.add(day) } }
                            Button("Remove this half day") { removeAdded() }
                        }
                        .buttonStyle(OutlineButtonStyle())
                    } else {
                        workAnyway(false)
                    }
                case .working(let t):
                    Text(t).font(.system(size: 12))
                    Text(sourceLine(facts)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    workAnyway(true)
                default:
                    Text(src.title).font(.system(size: 12))
                    Text(sourceLine(facts)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    workAnyway(false)
                }
                if facts.winner(day)?.shadowedAdded == true {
                    // Added in Eevn too, but a higher source wins; the entry can still be removed.
                    HStack(spacing: 8) {
                        Text("Also added in Eevn. The source above takes priority.").foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Remove") { removeAdded() }.buttonStyle(OutlineButtonStyle())
                    }
                    .padding(.top, 2)
                }
            } else {
                Text("Workday. Click a day in the month to mark it off.").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Take this day off") { model.change("day off added: \(day)") { $0.daysOff.add(day) } }
                    Button("Half day") { model.change("half day: \(day)") { $0.daysOff.addHalf(day) } }
                        .help("Off after \(DaysOffView.halfEnd(model.settings)); counts as half a workday")
                }
                .buttonStyle(OutlineButtonStyle())
            }
        }
        .font(.system(size: 11))
    }

    func sourceLine(_ facts: DayFacts) -> String {
        if facts.holidays[day] != nil {
            let byURL = model.settings.holidayCalendarID?.hasPrefix("feed:") == true ? ", by URL" : ""
            return "Source: Public holidays calendar (\(model.holidayCalendarTitle ?? "Holidays")\(byURL)), picked under Calendars"
        }
        if let c = facts.calendar[day]?.first, let open = c.range(of: " (", options: .backwards) {
            let cal = c[open.upperBound...].dropLast()
            return "Source: the \(cal) calendar, an event titled \u{201C}\(DayFacts.short(c))\u{201D}"
        }
        return "Source: your no-work-days file"
    }

    func removeAdded() {
        model.change("day off removed: \(day)") { $0.daysOff.remove(day); $0.dayOffLabels[day] = nil }
    }

    func workAnyway(_ on: Bool) -> some View {
        Toggle("Work this day anyway", isOn: Binding(get: { on }, set: { v in
            model.change(v ? "working anyway: \(day)" : "day off again: \(day)") {
                if v { $0.daysOff.workAnyway(day) } else { $0.daysOff.removed.remove(day) }
            }
        }))
        .toggleStyle(.checkbox)
        .font(.system(size: 12))
    }
}

struct RangeCard: View {
    @ObservedObject var model: AppModel
    let from: String
    let to: String
    /// "Last day is a half day": the range's last weekday is off from the midpoint of work hours.
    @Binding var lastHalf: Bool
    let onDone: () -> Void
    let onChange: (String, String) -> Void

    var weekdays: [String] {
        WorkCalendar.dates(from: from, through: to).filter { d in
            DaysOffView.date(d) != nil && !model.settings.isRegularDayOff(d)
        }
    }

    /// The last weekday, when it becomes a half day.
    var halfDay: String? { lastHalf ? weekdays.last : nil }

    /// Each changed weekday and the workday it takes away (1, or 0.5 for a half day or a
    /// day that was already a half day).
    var changes: [(day: String, lost: Double)] {
        let facts = DayFacts(model: model)
        return weekdays.compactMap { d in
            let now: Double = facts.isOff(d, weekend: false) ? 0 : (facts.isHalf(d) ? 0.5 : 1)
            let after: Double = d == halfDay ? 0.5 : 0
            return now - after > 0 ? (d, now - after) : nil
        }
    }

    /// Weekdays in the range that were added in Eevn (whole or half).
    var addedDays: [String] {
        let facts = DayFacts(model: model)
        return weekdays.filter { facts.hasAdded($0) }
    }

    var effect: String {
        let c = changes
        let lost = c.reduce(0) { $0 + $1.lost }
        guard lost > 0 else { return "These days are already off." }
        let n = Rounded.workdaysLeft(lost)
        let unit = "workday\(lost == 1 ? "" : "s")"
        guard let p = model.status.plan else { return "\(n) \(unit)." }
        let future = Set(p.futureWorkdays)
        let inCycle = c.filter { future.contains($0.day) }.reduce(0) { $0 + $1.lost }
        let left = p.futureWorkdays.reduce(0) { $0 + p.weight($1) }
        guard inCycle > 0 else { return "\(n) \(unit). They fall after this cycle, so today\u{2019}s plan doesn\u{2019}t change." }
        guard left - inCycle > 0 else { return "\(n) \(unit). That leaves no other workdays this cycle, so what\u{2019}s left stays with today." }
        let more = p.futureShare * left / (left - inCycle) - p.futureShare
        return "\(n) \(unit). Your other workdays get about \(Money.short(more)) more each."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New days off").font(.system(size: 13, weight: .semibold))
            HStack(spacing: 10) {
                field("From", from) { onChange($0, max($0, to)) }
                field("To", to) { onChange(min(from, $0), $0) }
            }
            Toggle(isOn: $lastHalf) {
                HStack(spacing: 6) {
                    Text("Last day is a half day")
                    Text("(off after \(DaysOffView.halfEnd(model.settings)))").foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
            }
            .toggleStyle(.checkbox)
            Text(effect).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Add days off") {
                    let c = changes, half = halfDay
                    model.change("days off added: \(Fmt.day(from)) to \(Fmt.day(to))\(half.map { ", half day \(Fmt.day($0))" } ?? "")") { s in
                        for (d, _) in c where d != half { s.daysOff.add(d) }
                        if let half, c.contains(where: { $0.day == half }) { s.daysOff.addHalf(half) }
                    }
                    onDone()
                }
                .buttonStyle(FilledButtonStyle()).disabled(changes.isEmpty)
                if !addedDays.isEmpty {
                    let a = addedDays
                    Button("Remove added (\(a.count))") {
                        model.change("days off removed: \(Fmt.day(from)) to \(Fmt.day(to))") { s in
                            for d in a { s.daysOff.remove(d); s.dayOffLabels[d] = nil }
                        }
                        onDone()
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .help("Removes the days in this range that were added in Eevn")
                }
                Button("Cancel") { onDone() }.buttonStyle(OutlineButtonStyle())
            }
        }
        .font(.system(size: 11))
    }

    func field(_ label: String, _ value: String, set: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).foregroundStyle(.secondary)
            DateField(value: value, set: set)
        }
    }
}

/// "Add calendar by URL": a name and an iCal (ICS) address, saved to the keychain.
struct AddFeedForm: View {
    @ObservedObject var model: AppModel
    @State var role: CalendarFeed.Role
    let onDone: () -> Void
    @State private var name = ""
    @State private var address = ""
    @State private var error: String?
    @Environment(\.colorScheme) private var scheme

    init(model: AppModel, role: CalendarFeed.Role, onDone: @escaping () -> Void) {
        self.model = model
        _role = State(initialValue: role)
        self.onDone = onDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add calendar by URL").font(.system(size: 13, weight: .semibold))
            Group {
                TextField("Name", text: $name, prompt: Text("Name, like Company Holidays")).textFieldStyle(.roundedBorder)
                SecureField("iCal address", text: $address, prompt: Text("iCal (ICS) address")).textFieldStyle(.roundedBorder)
            }
            .controlSize(.regular)
            Text("In Google Calendar: Settings > your calendar > Integrate calendar > Secret address in iCal format.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Use for", selection: $role) {
                Text("Days off (events titled with your words)").tag(CalendarFeed.Role.daysOff)
                Text("Public holidays (every all-day event)").tag(CalendarFeed.Role.holidays)
            }
            .pickerStyle(.radioGroup)
            .font(.system(size: 12))
            Text("The address is kept in your keychain, never in Eevn\u{2019}s files. Eevn reads the calendar every 6 hours.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button("Add calendar") {
                    if let e = model.addFeed(name: name, address: address, role: role) { error = e } else { onDone() }
                }
                .buttonStyle(FilledButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || address.isEmpty)
                Button("Cancel") { onDone() }.buttonStyle(OutlineButtonStyle())
            }
        }
        .font(.system(size: 12))
        .padding(13)
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? 300, subviews)
        let h = rows.map { $0.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0 }.reduce(0, +)
            + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: proposal.width ?? 300, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            let h = row.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0
            for i in row {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (h - s.height) / 2), proposal: .unspecified)
                x += s.width + spacing
            }
            y += h + spacing
        }
    }

    func arrange(_ width: CGFloat, _ subviews: Subviews) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var x: CGFloat = 0
        for i in subviews.indices {
            let w = subviews[i].sizeThatFits(.unspecified).width
            if x + w > width, !rows[rows.count - 1].isEmpty { rows.append([]); x = 0 }
            rows[rows.count - 1].append(i)
            x += w + spacing
        }
        return rows
    }
}

/// The comps' primary button: filled with the text color, label in the background color.
struct FilledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        return configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(hex: dark ? 0x262626 : 0xF5F5F5))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 16)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: dark ? 0xF5F5F7 : 0x1D1D1F).opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Rectangle())
            .hoverFill(cornerRadius: 6, filled: true)
            .opacity(enabled ? 1 : 0.4)
    }
}

/// The comps' secondary button: 24 pt tall, filled with the card color, thin gray border.
struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        return configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(hex: dark ? 0xF5F5F7 : 0x1D1D1F))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 16)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: dark ? 0x3A3A3C : 0xFFFFFF).opacity(configuration.isPressed ? 0.7 : 1)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: dark ? 0x545458 : 0xD0D0D0), lineWidth: 1))
            .contentShape(Rectangle())
            .hoverFill(cornerRadius: 6)
            .opacity(enabled ? 1 : 0.5)
    }
}

/// One calendar added by URL. The remove button shows on hover, as in the comps.
struct FeedRow: View {
    let feed: CalendarFeed
    let status: String
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false

    var body: some View {
        let f = feed
        let failed = f.lastError != nil
        HStack(alignment: .top, spacing: 6) {
            if f.role == .daysOff {
                Toggle("", isOn: Binding(get: { f.enabled }, set: { model.setFeedEnabled(f.id, $0) }))
                    .toggleStyle(.checkbox).labelsHidden()
            } else {
                SourceMark(kind: 0, color: DayOffColors.holiday(scheme == .dark), size: 7).frame(width: 14, height: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(f.name)
                    Text(failed ? "By URL" : status).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                if failed {
                    Text(status).font(.system(size: 11))
                        .foregroundStyle(DayOffColors.warnText(scheme == .dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Button { model.removeFeed(f.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 16, height: 16).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hoverFill(Circle())
            .opacity(hover ? 1 : 0)
            .help("Remove \(f.name)")
            .accessibilityLabel("Remove \(f.name)")
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// A date shown the comps' way ("Mon, Dec 21") that opens a calendar to change it.
struct DateField: View {
    let value: String
    let set: (String) -> Void
    @State private var open = false
    @Environment(\.colorScheme) private var scheme

    var label: String {
        guard let d = DaysOffView.date(value) else { return value }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = DaysOffView.cal.timeZone
        f.dateFormat = "EEE, MMM d"
        return f.string(from: d)
    }

    var body: some View {
        let dark = scheme == .dark
        Button { open = true } label: {
            Text(label).font(.system(size: 12)).monospacedDigit()
                .padding(.horizontal, 8).frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: dark ? 0x404040 : 0xFFFFFF)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: dark ? 0x595959 : 0xCCCCCC), lineWidth: 1))
                .hoverFill(cornerRadius: 5)
        }
        .buttonStyle(.plain)
        .accessibilityValue(label)
        .popover(isPresented: $open) {
            DatePicker("", selection: Binding(get: { DaysOffView.date(value) ?? Date() }, set: { set(DaysOffView.iso($0)); open = false }),
                       displayedComponents: .date)
                .labelsHidden().datePickerStyle(.graphical).environment(\.timeZone, DaysOffView.cal.timeZone)
                .padding(8)
        }
    }
}

/// A Days off side-column card: window color, a 0.5 pt separator border, 8 pt corners, 12 pt inside.
struct SideCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(DayOffColors.card(scheme == .dark)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DayOffColors.cardStroke(scheme == .dark), lineWidth: 0.5))
    }
}
