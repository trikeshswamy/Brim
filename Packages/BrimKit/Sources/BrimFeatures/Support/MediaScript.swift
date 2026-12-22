import Observation
import SwiftUI

/// Plays the Music tab's own gestures from a script: the site's recordings (`--site-capture`, Brim Dev only) show a
/// real two-finger swipe between players and the real Sound page, through the same code your fingers and clicks
/// reach. Nil in Brim, so nothing here ever runs for you.
@MainActor @Observable
public final class MediaScript {
    public struct Swipe: Equatable {
        public let dx: Double
        public let ended: Bool
        public let speed: Double
        fileprivate let id = UUID()
    }

    public private(set) var swipe: Swipe?
    /// The Sound page (the output button's page) open or closed.
    public var soundOpen = false

    public init() {}

    /// Fingers have moved `dx` points so far (negative: the song goes left, towards the player on the right).
    public func drag(_ dx: Double) { swipe = Swipe(dx: dx, ended: false, speed: 0) }
    /// The fingers lift after `dx` points, moving at `speed` points a second.
    public func release(_ dx: Double, speed: Double) { swipe = Swipe(dx: dx, ended: true, speed: speed) }
}

extension EnvironmentValues {
    @Entry public var mediaScript: MediaScript? = nil
}
