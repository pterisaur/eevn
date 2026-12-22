import CoreGraphics

/// The menu bar panel's look, from the comp's popover frame (Figma 155:2): a 12 pt corner
/// radius, no edge or stroke, and a soft drop shadow (Figma blur 24, y 8). The window keeps a
/// transparent margin around the content big enough for the whole shadow: three times its
/// radius on each side, less the offset above and plus it below (36, 28 above, 44 below), so
/// it fades out before any window edge.
public enum PanelChrome {
    public static let width: CGFloat = 340
    public static let cornerRadius: CGFloat = 12
    /// No border, ever (the popover's standing rule).
    public static let borderWidth: CGFloat = 0
    public static let shadowRadius: CGFloat = 12
    public static let shadowOffsetY: CGFloat = 8
    public static let shadowOpacity: Float = 0.16
    public static let marginSide: CGFloat = 3 * shadowRadius
    public static let marginTop: CGFloat = 3 * shadowRadius - shadowOffsetY
    public static let marginBottom: CGFloat = 3 * shadowRadius + shadowOffsetY
    /// Between the menu bar's bottom edge and the panel's top.
    public static let gap: CGFloat = 4
    /// The panel stays this far inside the screen's visible frame.
    public static let screenInset: CGFloat = 8
}

/// Where the panel sits. Screen coordinates (origin bottom left, y up), as AppKit uses.
public enum PanelGeometry {
    /// The content's frame: centered under the status item, its top `gap` below the item,
    /// then moved sideways to stay `inset` inside the visible frame. The top never rises above
    /// the visible frame (the menu bar's bottom edge).
    public static func contentFrame(anchor: CGRect, size: CGSize, visible: CGRect,
                                    gap: CGFloat = PanelChrome.gap, inset: CGFloat = PanelChrome.screenInset) -> CGRect {
        var top = min(anchor.minY, visible.maxY)
        // An item pushed off the screen (too many menu bar items, or hidden by a menu bar
        // manager): open at the top of the visible frame instead.
        if top - gap - size.height < visible.minY { top = visible.maxY }
        top -= gap
        var x = anchor.midX - size.width / 2
        x = max(visible.minX + inset, min(x, visible.maxX - inset - size.width))
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// The window's frame around that content, with room for the shadow.
    public static func windowFrame(content c: CGRect) -> CGRect {
        CGRect(x: c.minX - PanelChrome.marginSide, y: c.minY - PanelChrome.marginBottom,
               width: c.width + 2 * PanelChrome.marginSide,
               height: c.height + PanelChrome.marginTop + PanelChrome.marginBottom)
    }

    /// The content's frame inside the window, in the window's own coordinates.
    public static func contentInWindow(windowSize s: CGSize) -> CGRect {
        CGRect(x: PanelChrome.marginSide, y: PanelChrome.marginBottom,
               width: s.width - 2 * PanelChrome.marginSide,
               height: s.height - PanelChrome.marginTop - PanelChrome.marginBottom)
    }

    /// A new height with the top edge kept in place (Logged cost expanding or collapsing).
    public static func resized(_ f: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: f.minX, y: f.maxY - height, width: f.width, height: height)
    }
}

/// What opens and closes the panel.
public enum PanelEvent: Sendable {
    case iconClick, outsideClick, escape, otherMenuOpened, spaceChanged, screensChanged, otherAppActivated
}

public enum PanelState: Sendable, Equatable {
    case closed, open

    /// The icon toggles; everything else closes.
    public func next(_ e: PanelEvent) -> PanelState {
        if case .iconClick = e { return self == .open ? .closed : .open }
        return .closed
    }
}
