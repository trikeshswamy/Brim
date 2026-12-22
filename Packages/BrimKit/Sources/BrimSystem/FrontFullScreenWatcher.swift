import AppKit
import ApplicationServices
import BrimCore

/// Whether the front app's window is in macOS full screen (your report, 2026-10-02: the pill drew the eye over
/// full-screen content). Read through Accessibility (the window's `AXFullScreen`, checked on your Mac: Dia in full
/// screen said yes), only when the front app or the Space changes, and once more 0.75 s later when the full-screen
/// animation has settled. Never on a timer.
///
/// Also a window that covers the screen without macOS's full screen (IINA's legacy full screen: `ScreenTakeover`).
/// That one changes no Space and no app, so the front app's window moving or resizing asks again too (Accessibility
/// notifications, 0.3 s after the last one, so a window drag asks once).
@MainActor
public final class FrontFullScreenWatcher {
    /// Called on the main thread, only when the answer changes.
    public var onChange: ((Bool) -> Void)?
    private var current = false
    private var observers: [NSObjectProtocol] = []
    private var settle: DispatchWorkItem?
    private var windowWatch: AXObserver?
    private var watchedPID: pid_t = 0
    private var watchedWindow: AXUIElement?

    public init() {}

    public func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            })
        }
        check()
    }

    private func check() {
        watchWindows()
        read()
        settle?.cancel()
        let again = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.read() } }
        settle = again
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: again)
    }

    /// A window of the front app moved or resized, or another of its windows came forward: ask once it's still.
    private func windowChanged(_ notification: String) {
        if notification == kAXFocusedWindowChangedNotification as String { watchFocusedWindow() }
        settle?.cancel()
        let again = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.read() } }
        settle = again
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: again)
    }

    /// Follows the front app's windows (only that app's, and only with Accessibility allowed).
    private func watchWindows() {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        guard pid != watchedPID else { return }
        if let old = windowWatch {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old), .defaultMode)
        }
        windowWatch = nil
        watchedWindow = nil
        watchedPID = pid
        var made: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<FrontFullScreenWatcher>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated { watcher.windowChanged(name) }
        }
        guard AXObserverCreate(pid, callback, &made) == .success, let made else { return }
        let app = AXUIElementCreateApplication(pid)
        for name in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification,
                     kAXWindowResizedNotification, kAXWindowMovedNotification] {
            AXObserverAddNotification(made, app, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .defaultMode)
        windowWatch = made
        watchFocusedWindow()
    }

    /// Moves and resizes arrive on the window itself, so the focused one is watched too.
    private func watchFocusedWindow() {
        guard let observer = windowWatch else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        if let old = watchedWindow {
            AXObserverRemoveNotification(observer, old, kAXWindowResizedNotification as CFString)
            AXObserverRemoveNotification(observer, old, kAXWindowMovedNotification as CFString)
        }
        watchedWindow = nil
        let app = AXUIElementCreateApplication(watchedPID)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var window: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return }
        let element = window as! AXUIElement
        AXObserverAddNotification(observer, element, kAXWindowResizedNotification as CFString, refcon)
        AXObserverAddNotification(observer, element, kAXWindowMovedNotification as CFString, refcon)
        watchedWindow = element
    }

    /// Asks off the main thread (an app that doesn't answer can take up to 0.5 s), answers on it.
    private func read() {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return update(false) }
        // Brim's own full-screen player isn't another app's full screen: it hides the island itself, and once it closed
        // Brim stayed the front app with nothing left to report a change, so the island stayed hidden until another
        // app came forward (your report, 2026-12-12: gone after Esc until you pushed the edge).
        guard front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return update(false) }
        let pid = front.processIdentifier
        let screens = Self.screens()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let full = Self.isFullScreen(pid: pid) || Self.coversAScreen(pid: pid, screens: screens)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(full) } }
        }
    }

    private func update(_ full: Bool) {
        guard full != current else { return }
        current = full
        Log.island.notice("Front window full screen: \(full, privacy: .public)")
        onChange?(full)
    }

    /// Each screen in the window server's coordinates (top-left origin), with its menu bar's height.
    private static func screens() -> [(frame: CGRect, menuBar: CGFloat)] {
        guard let top = NSScreen.screens.first?.frame.maxY else { return [] }
        return NSScreen.screens.map { screen in
            let f = screen.frame
            return (CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height), f.maxY - screen.visibleFrame.maxY)
        }
    }

    /// One of the front app's windows covers a whole screen, at any layer (window bounds need no permission).
    nonisolated private static func coversAScreen(pid: pid_t, screens: [(frame: CGRect, menuBar: CGFloat)]) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let windows: [ScreenTakeover.Window] = list.compactMap { info in
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return ScreenTakeover.Window(pid: owner, layer: info[kCGWindowLayer as String] as? Int ?? 0,
                                         alpha: info[kCGWindowAlpha as String] as? Double ?? 1, bounds: rect)
        }
        return ScreenTakeover.frontAppCovers(windows, frontPID: pid, screens: screens)
    }

    nonisolated private static func isFullScreen(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var window: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return false }
        var full: AnyObject?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, "AXFullScreen" as CFString, &full) == .success else { return false }
        return (full as? Bool) ?? false
    }
}
