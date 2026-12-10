import SwiftUI
/// Things the island asks the app to do. The app target owns windows, so it provides these.
public struct IslandActions {
    public var openSettings: () -> Void
    public var openFullScreenPlayer: () -> Void
    public var quit: () -> Void
    /// The coffee in the tab row: keep-awake's lengths, as the same menu the pill's right-click shows.
    public var keepAwakeMenu: () -> Void
    /// The + in the Calendar tab (Quick add, 2026-11-23): opens the box under the island.
    public var quickAdd: () -> Void

    public init(openSettings: @escaping () -> Void, openFullScreenPlayer: @escaping () -> Void = {},
                quit: @escaping () -> Void, keepAwakeMenu: @escaping () -> Void = {},
                quickAdd: @escaping () -> Void = {}) {
        self.openSettings = openSettings
        self.openFullScreenPlayer = openFullScreenPlayer
        self.quit = quit
        self.keepAwakeMenu = keepAwakeMenu
        self.quickAdd = quickAdd
    }

    /// For previews and tests: does nothing.
    public static let none = IslandActions(openSettings: {}, quit: {})
}

/// Something drawn in a tab in place of its usual page (2026-11-23: the end-of-session card in the Timers tab). It
/// fits the tab's one height, so the island doesn't grow for it.
public struct IslandCard {
    /// It's showing in place of the tab's page (the tab keeps its usual height).
    public var isShowing: () -> Bool
    public var content: () -> AnyView
    /// A click anywhere on it: it wants the keyboard.
    public var onClick: () -> Void

    public init(isShowing: @escaping () -> Bool, content: @escaping () -> AnyView, onClick: @escaping () -> Void = {}) {
        self.isShowing = isShowing
        self.content = content
        self.onClick = onClick
    }
}
