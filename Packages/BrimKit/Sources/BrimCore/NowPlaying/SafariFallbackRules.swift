import Foundation

/// When the Safari fallback looks at Safari (2026-10-26). A full look at one large page took 3–7 s of work every
/// second while nothing played, so it now looks only when there's a reason: a WebKit process (Safari's pages) is
/// playing sound, or did within the last minute (so a video you paused still shows, and the island's paused-pill
/// rules can run). With Safari closed or silent, no looking at all.
public enum SafariFallbackRules {
    /// After the sound stops: keep looking this long (the kept pill hides after a minute paused anyway).
    public static let afterSound: TimeInterval = 60

    public static func shouldLook(safariRunning: Bool, webAudioPlaying: Bool, lastHeard: Date?, now: Date) -> Bool {
        guard safariRunning else { return false }
        if webAudioPlaying { return true }
        guard let lastHeard else { return false }
        return now.timeIntervalSince(lastHeard) < afterSound
    }

    /// How long to wait before the next check: every second while sound plays (positions stay current), every two
    /// otherwise (the check itself is then just two cheap questions to macOS).
    public static func interval(webAudioPlaying: Bool) -> TimeInterval { webAudioPlaying ? 1 : 2 }

    /// A video whose player shows Brim no buttons (2026-12-16) is known only by Safari's own sound: it plays while
    /// Safari makes sound, shows paused for `afterSound` after that, then goes. Never heard from Safari: not shown, so
    /// a muted video on a page while another app's web view plays sound stays out of the island.
    public static func keepsVideoOnly(safariLastHeard: Date?, now: Date) -> Bool {
        guard let safariLastHeard else { return false }
        return now.timeIntervalSince(safariLastHeard) < afterSound
    }
}
