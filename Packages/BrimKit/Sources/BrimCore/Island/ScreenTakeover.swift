import CoreGraphics

/// A window that covers the whole screen without macOS's own full screen: IINA's "legacy" full screen (your report,
/// 2026-12-10: the pill stayed over a full-screen video), a game, a slideshow. macOS says nothing (no `AXFullScreen`, no
/// new Space), and another app can't see the menu bar hide (checked on your Mac: its window and the visible area don't
/// change). What gives it away: a normal window always starts below the menu bar, this one starts above it.
public enum ScreenTakeover {
    /// All in the window server's coordinates (top-left origin). `menuBarHeight` is the screen's top minus its visible
    /// area's top (34 pt on your Mac); 0 when the menu bar hides itself, and then this never answers yes, because a
    /// zoomed window can reach the top too.
    public static func covers(window: CGRect, screen: CGRect, menuBarHeight: CGFloat) -> Bool {
        let slack: CGFloat = 1
        guard menuBarHeight > slack else { return false }
        return window.minX <= screen.minX + slack && window.maxX >= screen.maxX - slack
            && window.maxY >= screen.maxY - slack
            && window.minY < screen.minY + menuBarHeight - slack
    }

    /// One on-screen window as the window server lists it.
    public struct Window: Equatable, Sendable {
        public var pid: Int32
        public var layer: Int
        public var alpha: Double
        public var bounds: CGRect
        public init(pid: Int32, layer: Int, alpha: Double = 1, bounds: CGRect) {
            self.pid = pid; self.layer = layer; self.alpha = alpha; self.bounds = bounds
        }
    }

    /// Any visible window of the front app covers a screen, at any layer up to the screen saver's. IINA's legacy full
    /// screen lifts its video to layer 3 and adds a black strip at layer 24 over the camera (recorded on your Mac,
    /// 2026-12-11), so looking only at normal windows (layer 0) never saw it.
    public static func frontAppCovers(_ windows: [Window], frontPID: Int32,
                                      screens: [(frame: CGRect, menuBar: CGFloat)]) -> Bool {
        windows.contains { window in
            window.pid == frontPID && window.alpha > 0 && (0..<1000).contains(window.layer)
                && screens.contains { covers(window: window.bounds, screen: $0.frame, menuBarHeight: $0.menuBar) }
        }
    }
}
