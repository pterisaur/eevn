import SwiftUI
import TaktiCore

/// Test aid: the three widgets in light and dark, laid out as the Figma Widgets frame
/// (2052 by 478 pt, 48 pt in), at 2x.
@MainActor
enum WidgetSnapshot {
    static func write(_ model: AppModel, to path: String) {
        let content = WidgetContent(status: model.status, chart: model.chart)
        let palette = model.settings.scheme
        let row = HStack(alignment: .top, spacing: 32) {
            ForEach([false, true], id: \.self) { dark in
                ForEach(EevnWidgetView.Size.allCases, id: \.self) { size in
                    EevnWidgetView(content: content, palette: palette, size: size)
                        .frame(width: size.points.width, height: size.points.height)
                        .background(EevnWidgetView.background(dark: dark))
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .environment(\.colorScheme, dark ? .dark : .light)
                }
            }
        }
        .padding(48)
        .frame(width: 2052, height: 478, alignment: .topLeading)
        .background(Color(hex: 0xEDEDED))
        let r = ImageRenderer(content: row)
        r.scale = 2
        guard let cg = r.cgImage else { return }
        try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
