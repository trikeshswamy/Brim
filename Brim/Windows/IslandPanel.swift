import AppKit
import SwiftUI

/// The borderless, see-through window the island is drawn in.
/// Floats above the menu bar on every Space and never takes keyboard focus from your app, with one exception:
/// while Quick add's form is open, after you clicked its + (docs/05-interaction-model.md §4, 2026-11-23).
final class IslandPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar                  // 25: above the menu bar (24), proven in the spike
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                   // SwiftUI draws the island's own shadow
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = Self.everyDesktop
        ignoresMouseEvents = true           // the window controller turns this on only while expanded
        allowsToolTipsWhenApplicationIsInactive = true  // Brim is never the active app; without this no hover hint shows
    }

    /// Only while Quick add's form is open (`IslandWindowController.setTyping`).
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
}

extension NSWindow {
    /// On every Desktop (Space), over full-screen apps, never in ⌘` and never moved by Mission Control.
    static let everyDesktop: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

    /// Asks the window server again for every Desktop. Your daily Brim's island was found on Desktop 1 only
    /// (2026-12-12), its pointer strip still on both: the flag was still set in AppKit, the window server had lost it.
    /// Clearing first makes it a real change (the same value again could be skipped); checked to bring a pinned
    /// panel back to both Desktops.
    func joinEveryDesktop() {
        collectionBehavior = []
        collectionBehavior = Self.everyDesktop
    }
}

/// Lets the first click on a button work even though Brim is never the active app.
/// Without this, macOS would treat the first click as "focus this window" and drop it.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
