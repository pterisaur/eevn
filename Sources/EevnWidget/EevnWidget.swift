import os
import SwiftUI
import TaktiCore
import TaktiUI
import WidgetKit

// The widget extension. It is sandboxed: it only reads widget/widget.json, which the app writes.

struct WidgetEntry: TimelineEntry {
    let date: Date
    let content: WidgetContent
    let palette: String?
}

struct Provider: TimelineProvider {
    static let log = Logger(subsystem: Brand.bundleID, category: "widget")

    /// The real home folder, not the sandbox container's.
    static func file() -> WidgetFile? {
        guard let dir = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        let root = URL(fileURLWithPath: String(cString: dir))
            .appendingPathComponent("Library/Application Support/\(Brand.dataFolderName)")
        let f = JSON.read(WidgetFile.self, from: Paths(root: root).widget)
        log.notice("Eevn: widget file \(f == nil ? "not readable" : "read, \(f!.entries.count) entries", privacy: .public)")
        return f
    }

    static func entries(_ now: Date) -> [WidgetEntry] {
        guard let f = file() else { return [empty(now)] }
        let due = f.due(at: now).map { WidgetEntry(date: $0.date, content: $0.content, palette: f.palette) }
        return due.isEmpty ? [empty(now)] : due
    }

    /// Before the app has written anything: the popover's first-run words.
    static func empty(_ now: Date) -> WidgetEntry {
        let st = StatusBuilder.build(file: ReadingFile(), settings: TaktiCore.Settings(), history: [], localToday: nil, now: now)
        let chart = st.display.firstRunDays.map { ChartModel.placeholder(days: $0, today: st.display.firstRunToday) }
        return WidgetEntry(date: now, content: WidgetContent(status: st, chart: chart), palette: nil)
    }

    func placeholder(in context: Context) -> WidgetEntry { Self.entries(.now)[0] }
    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) { completion(Self.entries(.now)[0]) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        // The app asks for a redraw when something changes; this is the backstop.
        completion(Timeline(entries: Self.entries(.now), policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

struct EntryView: View {
    let entry: WidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var size: EevnWidgetView.Size {
        switch family {
        case .systemSmall: return .small
        case .systemMedium: return .medium
        default: return .large
        }
    }

    var body: some View {
        EevnWidgetView(content: entry.content, palette: Palette.scheme(entry.palette), size: size, flat: mode != .fullColor)
            .containerBackground(for: .widget) { EevnWidgetView.background(dark: scheme == .dark) }
            .widgetURL(Brand.monthURL)
    }
}

struct EevnToday: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Brand.widgetKind, provider: Provider()) { EntryView(entry: $0) }
            .configurationDisplayName(Brand.name)
            .description("What\u{2019}s left of your Claude budget or limit today, and your pace.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

@main
struct EevnWidgets: WidgetBundle {
    var body: some Widget { EevnToday() }
}
