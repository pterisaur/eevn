import Foundation
import CoreGraphics

/// Pure checks behind two first-run helpers in the app: "Move to Applications?" and
/// "your menu bar icon is hidden".
public enum AppPlacement {
    /// True when the app bundle sits in /Applications or ~/Applications (at any depth).
    public static func isInApplications(_ bundlePath: String, home: String = NSHomeDirectory()) -> Bool {
        let p = (bundlePath as NSString).standardizingPath
        for root in ["/Applications", (home as NSString).appendingPathComponent("Applications")] {
            if p.hasPrefix(root + "/") { return true }
        }
        return false
    }

    /// One display as the check sees it: its frame (global, bottom-left origin) and, on a
    /// MacBook with a notch, the notch's horizontal span (between the two areas macOS reports
    /// beside the camera housing).
    public struct Screen: Equatable {
        public var frame: CGRect
        public var notch: ClosedRange<CGFloat>?
        public init(frame: CGRect, notch: ClosedRange<CGFloat>? = nil) {
            self.frame = frame
            self.notch = notch
        }
    }

    /// True when a status item's button window can't be seen: not visible, an empty frame,
    /// off every screen (where menu bar managers push the items they hide), or centered
    /// behind a notch (where macOS puts items that don't fit).
    public static func iconIsHidden(visible: Bool, frame: CGRect?, screens: [Screen]) -> Bool {
        guard visible, let f = frame, f.width > 0, f.height > 0 else { return true }
        let mid = CGPoint(x: f.midX, y: f.midY)
        guard let s = screens.first(where: { $0.frame.contains(mid) }) else { return true }
        if let n = s.notch, n.contains(mid.x) { return true }
        return false
    }
}
