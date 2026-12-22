import Foundation

/// What Spotify or Music announced about itself. Both post a system-wide notification on every play, pause,
/// and track change, with no permission needed (checked 2026-09-30, Spotify 1.3.0 on macOS 27:
/// "Player State", "Name", "Artist", "Album", "Duration" in ms, "Playback Position" in s; no artwork).
public struct PlayerAnnouncement: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case playing, paused, stopped
    }

    public var player: ScriptablePlayer
    public var state: State
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval?
    /// Position when announced. Spotify includes it; Music doesn't (Brim asks Music when it needs it).
    public var position: TimeInterval?
    /// Spotify's "spotify:track:…" ("Track ID"), for its cover when macOS's Now Playing is on another app (0.17.3).
    public var trackID: String?
    public var date: Date

    public init(player: ScriptablePlayer, state: State, title: String? = nil, artist: String? = nil,
                album: String? = nil, duration: TimeInterval? = nil, position: TimeInterval? = nil,
                trackID: String? = nil, date: Date) {
        self.player = player
        self.state = state
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.trackID = trackID
        self.date = date
    }

    /// The notification each player posts.
    public static func notificationName(for player: ScriptablePlayer) -> String {
        switch player {
        case .spotify: "com.spotify.client.PlaybackStateChanged"
        case .music: "com.apple.Music.playerInfo"
        }
    }

    /// Reads a notification's details. Durations arrive in milliseconds ("Duration" from Spotify,
    /// "Total Time" from Music); Spotify's position arrives in seconds.
    public static func parse(player: ScriptablePlayer, userInfo: [AnyHashable: Any], at date: Date) -> PlayerAnnouncement? {
        let state: State
        switch userInfo["Player State"] as? String {
        case "Playing": state = .playing
        case "Paused": state = .paused
        case "Stopped": state = .stopped
        default: return nil
        }
        func number(_ key: String) -> Double? { (userInfo[key] as? NSNumber)?.doubleValue }
        let milliseconds = number("Duration") ?? number("Total Time")
        return PlayerAnnouncement(player: player, state: state, title: userInfo["Name"] as? String,
                                  artist: userInfo["Artist"] as? String, album: userInfo["Album"] as? String,
                                  duration: milliseconds.map { $0 / 1000 }, position: number("Playback Position"),
                                  trackID: userInfo["Track ID"] as? String, date: date)
    }

    /// Same fields as a Now Playing item's identity, so a cover seen through macOS can be matched.
    public var identity: TrackIdentity { TrackIdentity(title: title ?? "", artist: artist, album: album) }

    /// As a Now Playing item, for when Brim shows this player itself.
    public func nowPlaying(artwork: Data?) -> NowPlaying? {
        guard state != .stopped, let title, !title.isEmpty else { return nil }
        return NowPlaying(title: title, artist: artist, album: album, bundleIdentifier: player.rawValue,
                          isPlaying: state == .playing, duration: duration, elapsed: position,
                          timestamp: position == nil ? nil : date, playbackRate: 1, artwork: artwork,
                          mediaType: "kMRMediaRemoteNowPlayingInfoTypeAudio")
    }
}

/// Spotify's and Music's own announcements. Live: system notifications; tests: a fake.
@MainActor
public protocol PlayerAnnouncementsService: AnyObject {
    var announcements: AsyncStream<PlayerAnnouncement> { get }
    func start()
}

/// Which source the island shows (your research item 2, 2026-09-30).
public enum NowPlayingSource: Hashable, Sendable {
    /// The app macOS reports as Now Playing.
    case system
    /// Spotify or Music on its own, because macOS's Now Playing app is paused while this one plays.
    case player(ScriptablePlayer)
    /// A video paused in another app (IINA, a browser) that macOS let go of when you resumed something else (your
    /// report, 2026-12-11: its edge bar vanished). Kept for `RememberRules.keep`; play opens that app.
    case remembered(String)
}

/// Remembering a paused video that lost macOS's Now Playing (2026-12-11, your pick: kept 30 minutes, play opens the
/// app). Brim hears IINA and browsers only through that one slot, so once Spotify takes it the video would be gone.
public enum RememberRules {
    public static let keep: TimeInterval = 30 * 60

    /// Worth remembering: macOS's Now Playing moved away from an app Brim can't reach on its own (not Spotify or
    /// Music: those it always knows). Playing or paused (your recording, 2026-12-12: Spotify resumed over a playing
    /// YouTube video and the video's page went, though it kept playing): Brim hears when it stops (`audibleApps`).
    public static func shouldRemember(leaving previous: NowPlaying?, for next: NowPlaying?) -> Bool {
        guard let previous, !previous.title.isEmpty,
              let app = previous.sourceBundleIdentifier, ScriptablePlayer(bundleID: app) == nil else { return false }
        return next?.sourceBundleIdentifier != app
    }

    /// The paused item as it stays: its position frozen at the moment it was let go.
    public static func frozen(_ item: NowPlaying, at date: Date) -> NowPlaying {
        var kept = item
        kept.elapsed = item.position(at: date)
        kept.timestamp = date
        kept.isPlaying = false
        kept.playbackRate = 0
        return kept
    }

    public static func isFresh(since: Date, now: Date) -> Bool { now.timeIntervalSince(since) < keep }
}

/// macOS keeps one Now Playing app: the last one that started playing. Pausing it doesn't hand Now Playing
/// back to Spotify, even while Spotify plays (you found this; seen live 2026-09-30). These rules pick what
/// you can actually hear. Pure, so they're unit-tested.
public enum SourceRules {
    /// `kept`: the app of the kept video (`RememberRules`); `keptPlaying`: the same, while it still makes sound.
    public static func preferred(system: NowPlaying?, players: [PlayerAnnouncement], current: NowPlayingSource,
                                 kept: String? = nil, keptPlaying: String? = nil) -> NowPlayingSource {
        // 1. macOS's Now Playing app is playing: show it (it's the one you started last).
        if system?.isPlaying == true { return .system }
        // Nothing at all in Now Playing: nothing to replace.
        guard let system else { return .system }
        // 2. It's paused, and Spotify or Music is playing: show the one you can hear.
        let systemPlayer = ScriptablePlayer(bundleID: system.sourceBundleIdentifier)
        let audible = players.filter { $0.state == .playing && $0.player != systemPlayer }
        if let latest = audible.max(by: { $0.date < $1.date }) { return .player(latest.player) }
        // 2b. A video macOS let go of still plays (you paused Spotify, YouTube in Dia goes on): show what you hear,
        // not the paused song (your recording, 2026-12-12: the island stayed on paused Spotify for 5 s).
        if let keptPlaying, keptPlaying != system.sourceBundleIdentifier { return .remembered(keptPlaying) }
        // 3. Nothing plays: keep what's on screen, so pausing Spotify doesn't jump back to an old video.
        if case .player(let shown) = current,
           players.contains(where: { $0.player == shown && $0.state == .paused }) { return current }
        // …and the kept video you were watching, paused now in its app, stays too.
        if case .remembered(let shown) = current, shown == kept { return current }
        return .system
    }

    /// The players a two-finger swipe on the Music tab moves between (your pick, 2026-11-26, Option A): macOS's Now
    /// Playing app first, then Spotify and Music on their own while they hold a song and aren't that same app. Always
    /// in this order, so a swipe left always goes the same way.
    public static func choices(system: NowPlaying?, players: [PlayerAnnouncement],
                               remembered: NowPlaying? = nil) -> [NowPlayingSource] {
        var list: [NowPlayingSource] = system == nil ? [] : [.system]
        let systemPlayer = ScriptablePlayer(bundleID: system?.sourceBundleIdentifier)
        for player in ScriptablePlayer.allCases where player != systemPlayer {
            guard let known = players.first(where: { $0.player == player }), known.state != .stopped,
                  known.title?.isEmpty == false else { continue }
            list.append(.player(player))
        }
        // Last: a paused video macOS let go of (not while it's macOS's Now Playing app again).
        if let app = remembered?.sourceBundleIdentifier, app != system?.sourceBundleIdentifier {
            list.append(.remembered(app))
        }
        return list
    }

    /// The player you swiped to stays on screen until it's gone, or until another one starts playing after your
    /// swipe (the one you started last wins, as without a swipe). Pressing play on the one you swiped to keeps it.
    public static func keepsPin(_ pin: NowPlayingSource, pinnedAt: Date, choices: [NowPlayingSource],
                                lastStart: NowPlayingSource?, startedAt: Date?) -> Bool {
        guard choices.contains(pin) else { return false }
        if let lastStart, let startedAt, lastStart != pin, startedAt > pinnedAt { return false }
        return true
    }
}
