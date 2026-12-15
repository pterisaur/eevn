import AppKit
import SwiftUI
import TaktiCore

/// The one hover treatment for everything Takti draws itself, so it stays consistent:
/// - buttons, rows, cells and chips: a light fill over the hit area (`hoverFill`),
/// - links: the pointing-hand cursor and an underline (`HoverLinkStyle`),
/// - chart bars: a 1 pt outline (in DaysChart and the Details chart).
/// Nothing moves, grows or lifts. System controls (switches drawn by macOS, pop-up menus,
/// steppers, checkboxes, text fields, the segmented tab control) keep their native hover.
enum Hover {
    /// Test aid: TAKTI_SNAPSHOT_HOVER=1 draws every hover state at once, for snapshots.
    static let forced = Env.all["TAKTI_SNAPSHOT_HOVER"] == "1"
    /// Test aid: TAKTI_SNAPSHOT_HOVER_ID draws only the element with this id hovered.
    static let forcedID = Env.all["TAKTI_SNAPSHOT_HOVER_ID"]

    /// The fill over a hovered element: the text color at a low strength.
    static func fill(_ scheme: ColorScheme, on filled: Bool = false) -> Color {
        if filled { return (scheme == .dark ? Color.black : Color.white).opacity(0.18) }
        return Color.primary.opacity(scheme == .dark ? 0.16 : 0.08)
    }
}

struct HoverFill<S: Shape>: ViewModifier {
    let shape: S
    /// True on a button filled with the text color, where a darker fill would not show.
    var filled = false
    /// Names the element for TAKTI_SNAPSHOT_HOVER_ID.
    var id: String? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay(shape.fill(Hover.fill(scheme, on: filled)).opacity((hovering || Hover.forced || (id != nil && id == Hover.forcedID)) && enabled ? 1 : 0).allowsHitTesting(false))
            .onHover { hovering = $0 }
    }
}

extension View {
    /// A light fill over the hit area while the pointer is over it.
    func hoverFill(cornerRadius: CGFloat = 6, filled: Bool = false) -> some View {
        modifier(HoverFill(shape: RoundedRectangle(cornerRadius: cornerRadius), filled: filled))
    }

    /// `filled`: the element is filled with the text color (an "on" switch, a primary button),
    /// so the hover lightens it in light mode and darkens it in dark mode instead.
    func hoverFill<S: Shape>(_ shape: S, filled: Bool = false, id: String? = nil) -> some View {
        modifier(HoverFill(shape: shape, filled: filled, id: id))
    }

    /// The pointing-hand cursor while the pointer is over a link.
    func linkCursor() -> some View {
        onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
    }
}

/// A text link: accent color, pointing-hand cursor, underlined while hovered.
struct HoverLinkStyle: ButtonStyle {
    var color: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, color: color)
    }

    struct Label: View {
        let configuration: ButtonStyleConfiguration
        let color: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(color.opacity(configuration.isPressed ? 0.7 : 1))
                .underline(hovering || Hover.forced)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .linkCursor()
        }
    }
}
