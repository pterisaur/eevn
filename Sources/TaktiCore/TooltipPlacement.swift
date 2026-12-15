import CoreGraphics

/// Where a chart tooltip goes so it is never clipped: above its anchor when there is room,
/// otherwise below it, and always shifted sideways and up or down to stay inside `bounds`.
public enum TooltipPlacement {
    /// The tooltip's center. `anchorX` and `anchorTop` are the hovered bar's center and top;
    /// `bounds` is the area the tooltip may use (the chart plus any room around it that is
    /// still inside the window). A tooltip larger than `bounds` is pinned to its top-left.
    public static func center(anchorX: CGFloat, anchorTop: CGFloat, size: CGSize, bounds: CGRect, gap: CGFloat = 4) -> CGPoint {
        let halfW = size.width / 2, halfH = size.height / 2
        let above = anchorTop - gap - halfH
        let below = anchorTop + gap + halfH
        var y = above - halfH >= bounds.minY ? above : below
        y = min(max(y, bounds.minY + halfH), bounds.maxY - halfH)
        y = max(y, bounds.minY + halfH)
        var x = min(max(anchorX, bounds.minX + halfW), bounds.maxX - halfW)
        x = max(x, bounds.minX + halfW)
        return CGPoint(x: x, y: y)
    }
}
