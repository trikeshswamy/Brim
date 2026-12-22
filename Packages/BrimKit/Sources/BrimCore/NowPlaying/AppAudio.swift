import Foundation

/// An app sending sound through CoreAudio, with its helpers folded in (Dia plays through
/// `company.thebrowser.browser.helper`, Safari through `com.apple.WebKit.GPU`: checked on your Mac, 2026-12-11).
public struct AudioApp: Equatable, Sendable, Identifiable {
    public var id: String { bundleID }
    public let bundleID: String
    /// CoreAudio's process objects for the app and its helpers: what a tap listens to.
    public var processes: [UInt32]
    /// Sending sound right now.
    public var isPlaying: Bool

    public init(bundleID: String, processes: [UInt32], isPlaying: Bool) {
        self.bundleID = bundleID
        self.processes = processes
        self.isPlaying = isPlaying
    }
}

/// macOS's "record system audio" permission, which turning one app down needs (Spotify and Music don't: they have
/// their own volume).
public enum AppAudioAccess: Equatable, Sendable { case allowed, denied, notAsked }

/// What happened when Brim tried to change an app's volume.
public enum AppGainResult: Equatable, Sendable {
    case done
    /// The output also records (a USB headset, a virtual device): Brim won't open its microphone.
    case outputHasInput
    case failed
}

/// One app's sound, turned down without touching the others (CoreAudio process taps).
@MainActor
public protocol AppAudioService: AnyObject {
    /// Called when apps start or stop sending sound, come or go, or the output changes.
    var onChange: (() -> Void)? { get set }
    func start()
    func apps() -> [AudioApp]
    func access() -> AppAudioAccess
    /// Shows macOS's own question once; answers whether Brim may.
    func requestAccess() async -> Bool
    /// 1 means untouched: Brim stops listening and the app plays as before, with nothing in between.
    func setGain(_ gain: Float, for app: AudioApp) -> AppGainResult
}

public enum AppVolumeRules {
    /// Your bar's position (0…1) → how loud. Squared, so the middle of the bar sounds like half (about −12 dB), the
    /// way the Mac's own volume feels.
    public static func gain(level: Double, muted: Bool) -> Float {
        muted ? 0 : Float(min(max(level, 0), 1) * min(max(level, 0), 1))
    }

    /// Full and not muted: no tap at all.
    public static func untouched(level: Double, muted: Bool) -> Bool { !muted && level >= 0.995 }

    /// Spotify and Music turn down through their own volume (no permission, no tap).
    public static func hasOwnVolume(_ bundleID: String) -> Bool { ScriptablePlayer(bundleID: bundleID) != nil }

    /// Apps made for playing media: while one is open it keeps its row, quiet or not (your pick, 2026-12-14: Spotify
    /// paused shouldn't vanish from the Sound page). Everything else (Slack, Messages, helpers) shows only while it
    /// plays or once you've set its level.
    public static let mediaApps: Set<String> = [
        "com.spotify.client", "com.apple.Music", "com.apple.podcasts", "com.apple.TV",
        "com.colliderli.iina", "org.videolan.vlc", "com.apple.QuickTimePlayerX",
        "company.thebrowser.dia", "company.thebrowser.Browser", "com.apple.Safari", "com.google.Chrome",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac",
    ]

    /// The rows: apps playing now first, then quiet ones: open media apps, and ones you turned down (they keep your
    /// level). Each part by name. Brim itself never shows. `running`: the apps open now (a quiet media app may have
    /// no sound connection yet, so CoreAudio alone wouldn't list it).
    public static func shown(_ apps: [AudioApp], changed: Set<String>, running: Set<String> = [],
                             name: (String) -> String, own: String) -> [AudioApp] {
        let listed = Set(apps.map(\.bundleID))
        let quietMedia = running.intersection(mediaApps).subtracting(listed).sorted()
            .map { AudioApp(bundleID: $0, processes: [], isPlaying: false) }
        return (apps + quietMedia)
            .filter { $0.bundleID != own
                && ($0.isPlaying || changed.contains($0.bundleID) || mediaApps.contains($0.bundleID)) }
            .sorted { a, b in
                if a.isPlaying != b.isPlaying { return a.isPlaying }
                return name(a.bundleID).localizedCaseInsensitiveCompare(name(b.bundleID)) == .orderedAscending
            }
    }
}
