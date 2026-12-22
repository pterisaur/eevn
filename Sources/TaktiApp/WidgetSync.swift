import AppKit
import TaktiCore
import WidgetKit

/// Keeps the desktop widgets current: writes widget/widget.json and asks macOS to redraw when
/// what they show changed, or after 10 minutes so the now tick and the age of the reading keep up.
@MainActor
enum WidgetSync {
    private static var shown: (palette: String?, content: WidgetContent)?
    private static var writtenAt = Date.distantPast
    private static var writing = false
    static let refreshEvery: TimeInterval = 10 * 60

    static func update(_ model: AppModel) {
        guard !model.smoke, !writing else { return }
        let now = Clock.now()
        let content = WidgetContent(status: model.status, chart: model.chart).withoutTick
        let palette = model.settings.palette
        let same = shown.map { $0.palette == palette && $0.content == content } ?? false
        guard !same || now.timeIntervalSince(writtenAt) >= refreshEvery else { return }
        writing = true
        let engine = model.engine
        Task {
            let ok = await Task.detached(priority: .utility) {
                (try? JSON.write(WidgetFile.build(engine: engine, now: now), to: engine.paths.widget)) != nil
            }.value
            writing = false
            guard ok else { return AppModel.log("widget file could not be written") }
            shown = (palette, content)
            writtenAt = now
            WidgetCenter.shared.reloadTimelines(ofKind: Brand.widgetKind)
        }
    }
}
