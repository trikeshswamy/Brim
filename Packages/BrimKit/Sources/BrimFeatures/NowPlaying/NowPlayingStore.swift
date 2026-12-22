import AppKit
import ImageIO
import Observation
import BrimCore

/// Now Playing state for the views.
/// Reads the service's events, sends commands, and tells the island when music starts or the song changes.
///
/// Two sources: macOS's Now Playing app (through the helper), and Spotify's and Music's own announcements.
/// macOS keeps the last app that started playing, even once it's paused, so while a paused browser holds
/// Now Playing and Spotify plays, the island shows Spotify and the buttons go to Spotify (`SourceRules`).
@Observable
public final class NowPlayingStore {
    public private(set) var item: NowPlaying?
    public private(set) var artwork: NSImage?
    /// The cover's real size in pixels (`CoverFit`: a small or wide one is shown as it is, not stretched square).
    public private(set) var artworkPixels: CGSize?
    /// Song, podcast, video in a browser, or film (`MediaKind`): how the full-screen player shows the picture.
    public var mediaKind: MediaKind { MediaKind.of(app: item?.sourceBundleIdentifier, pixels: artworkPixels) }
    /// Counts real cover changes: the kept pill flips its artwork when this changes (decision 12).
    public private(set) var artworkVersion = 0
    /// The waveform's colour, picked from the artwork once per song. Nil for black-and-white art.
    public private(set) var artworkTint: TintColor?
    /// Up to 4 of the art's colours, for the full-screen player's background. Empty for black-and-white art.
    public private(set) var artworkColors: [TintColor] = []
    public private(set) var sourceIcon: NSImage?
    /// The playing app's name, e.g. "Spotify" (for the icon's hover text).
    public private(set) var sourceName: String?
    public private(set) var availability: Availability = .starting
    public private(set) var helper = HelperStatus(processID: nil, restarts: 0)
    public private(set) var lastEventAt: Date?
    /// Shown right after a click, before the helper confirms. Cleared by the next event or after 1 s.
    public private(set) var pendingIsPlaying: Bool?
    /// Which source is on screen: macOS's Now Playing app, or Spotify/Music on its own.
    public private(set) var source: NowPlayingSource = .system
    /// The players you can swipe between on the Music tab (`SourceRules.choices`); one or none: nothing to swipe.
    public private(set) var choices: [NowPlayingSource] = []
    /// A command sent straight to Spotify or Music didn't go through: ⏮ ⏯ ⏭ fade, with the reason, for 5 s (then a
    /// click tries again). Separate from shuffle/repeat reads: Spotify 1.3.3 answers no reads, but its menu works.
    public private(set) var directControlFailed = false
    @ObservationIgnored private var failedReset: Task<Void, Never>?

    @ObservationIgnored private let service: any NowPlayingService
    @ObservationIgnored private let island: IslandCoordinator
    @ObservationIgnored private let players: (any PlayerAnnouncementsService)?
    @ObservationIgnored private let controls: (any PlayerControlsService)?
    /// Spotify's covers from its Web API, for when it's shown on its own (0.17.3). Nil: never asked.
    @ObservationIgnored private let coverSource: (any SpotifyCoverService)?
    /// A sharper still for a video with a small cover (YouTube in Dia); nil leaves the small one.
    @ObservationIgnored public var videoCovers: (any VideoCoverService)?
    @ObservationIgnored private var sharperCovers: [TrackIdentity: Data] = [:]
    @ObservationIgnored private var sharperAsked: Set<TrackIdentity> = []
    @ObservationIgnored private var sharperTries: [TrackIdentity: Int] = [:]
    /// Songs whose cover Brim asked Spotify for (once each), and the ones still on their way.
    @ObservationIgnored private var coversAsked: Set<TrackIdentity> = []
    @ObservationIgnored private var coversComing: Set<TrackIdentity> = []
    /// The song whose cover the pill is waiting for (it keeps the last one meanwhile).
    @ObservationIgnored private var waitingCoverFor: TrackIdentity?
    /// How long a switch away from macOS's Now Playing app waits, so a buffering video doesn't flicker.
    @ObservationIgnored private let switchDelay: Duration
    /// How long Now Playing must stay empty before the music counts as gone (it blanks for 0.1–0.4 s between songs).
    @ObservationIgnored private let blankHold: Duration
    @ObservationIgnored private var blankWait: Task<Void, Never>?
    /// Another app that started playing over the music on screen, and since when (see `show`).
    @ObservationIgnored private var newcomer: (app: String, since: Date)?
    @ObservationIgnored private var newcomerCheck: Task<Void, Never>?
    /// Waits `switchDelay` after another app starts playing, then pauses Spotify and Music (`pauseOthersAfterStart`).
    @ObservationIgnored private var oneAtATime: Task<Void, Never>?
    /// What one-at-a-time paused for an app's start, and when that app started: if it stops within
    /// `accidentalStart`, the songs come back (your 1.0 list, 2026-12-14: a video played by accident left Spotify paused).
    @ObservationIgnored private var pausedForStart: (app: String, players: [ScriptablePlayer], startedAt: Date)?
    static let accidentalStart: TimeInterval = 5   // your pick, 2026-12-14 (was 10)
    /// The clock (tests move it).
    @ObservationIgnored var now: () -> Date = Date.init
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var playersListener: Task<Void, Never>?
    @ObservationIgnored private var pendingReset: Task<Void, Never>?
    @ObservationIgnored private var pendingSwitch: Task<Void, Never>?
    /// The latest item from macOS's Now Playing, even while the island shows another source.
    @ObservationIgnored private var systemItem: NowPlaying?
    @ObservationIgnored private var announcements: [ScriptablePlayer: PlayerAnnouncement] = [:]
    /// The player you swiped to, and when (`SourceRules.keepsPin`).
    @ObservationIgnored private var pin: (source: NowPlayingSource, at: Date)?
    /// The last player that started playing, and when: a start after your swipe ends it.
    @ObservationIgnored private var lastStart: (source: NowPlayingSource, at: Date)?
    /// Covers seen through macOS's Now Playing (players' own announcements carry none). A few songs' worth.
    @ObservationIgnored private var covers: [TrackIdentity: Data] = [:]
    /// The cover's bytes on show (it can lag the item by up to `artworkWait` while a new song's cover comes).
    @ObservationIgnored private var shownCover: Data?
    /// True only while your swipe (or an edge-bar click) switches players: the song and its cover change at once.
    /// The 1 s newcomer wait and the 0.5 s cover wait are for apps changing by themselves (your recording,
    /// 2026-12-11: with IINA and Spotify both playing, every swipe showed the new song 1.07 s late, its cover 0.5 s later).
    @ObservationIgnored private var switchAsked = false
    @ObservationIgnored private var coverWait: Task<Void, Never>?

    public init(service: any NowPlayingService, island: IslandCoordinator,
                players: (any PlayerAnnouncementsService)? = nil, controls: (any PlayerControlsService)? = nil,
                coverSource: (any SpotifyCoverService)? = nil,
                switchDelay: Duration = .seconds(1), blankHold: Duration = .seconds(1)) {
        self.service = service
        self.island = island
        self.players = players
        self.controls = controls
        self.coverSource = coverSource
        self.switchDelay = switchDelay
        self.blankHold = blankHold
    }

    /// What the play/pause button shows: your click first, then the truth from macOS.
    public var isPlaying: Bool { pendingIsPlaying ?? item?.isPlaying ?? false }

    public func start() {
        guard listener == nil else { return }
        let events = service.events
        listener = Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
        service.start()
        if let players {
            let stream = players.announcements
            playersListener = Task { [weak self] in
                for await announcement in stream { self?.handle(announcement) }
            }
            players.start()
        }
    }

    public func stop() {
        service.stop()
        listener?.cancel()
        listener = nil
        playersListener?.cancel()
        playersListener = nil
    }

    // MARK: - Commands

    public func togglePlayPause() {
        Usage.note("media.playPause")
        // A kept video can't be played from here (macOS's route reaches the app now playing): its app comes forward.
        if opensAppToPlay { return openSourceApp() }
        let starting = !isPlaying
        pendingIsPlaying = !isPlaying
        pendingReset?.cancel()
        pendingReset = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.pendingIsPlaying = nil  // no confirmation within 1 s: show the real state again
        }
        // One plays at a time (your pick, 2026-12-12): starting this one pauses the others first. A kept video
        // can't be reached (macOS's route goes to the Now Playing app), so it plays on.
        let others = starting ? playingChoices.subtracting([source]) : []
        guard !others.isEmpty else { return send(.togglePlayPause) }
        Task { [weak self] in
            await self?.pause(others)
            self?.send(.togglePlayPause)
        }
    }

    /// One plays at a time for starts outside the island too (your test, 2026-12-12: YouTube resumed in Dia and
    /// Spotify played on). Once the app has played `switchDelay` (a Dia tab that plays for under a second on its
    /// own doesn't count), Spotify and Music playing beside it pause. The other way round, Spotify started in its
    /// own app can't pause Dia: by then macOS's route reaches Spotify, not Dia.
    private func pauseOthersAfterStart(of app: String?, resuming: Bool, stillPlaying: @escaping () -> Bool) {
        guard let controls else { return }
        oneAtATime?.cancel()
        let wait = resuming ? .zero : switchDelay
        let startedAt = now()
        oneAtATime = Task { [weak self] in
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard !Task.isCancelled, let self, stillPlaying() else { return }
            let started = ScriptablePlayer(bundleID: app)
            var paused: [ScriptablePlayer] = []
            for other in self.announcements.values where other.state == .playing && other.player != started {
                Log.nowPlaying.notice("One at a time: paused \(other.player.rawValue, privacy: .public)")
                _ = await controls.perform(.pause, in: other.player)
                paused.append(other.player)
            }
            if let app, !paused.isEmpty { self.pausedForStart = (app, paused, startedAt) }
        }
    }

    /// The app whose start paused your song stopped (paused, or its tab closed). Within `accidentalStart` of its start
    /// that was a slip: the song Brim paused plays again, unless you've since played or changed it yourself.
    private func startedAppStopped(_ app: String?) {
        guard let record = pausedForStart, record.app == app else { return }
        pausedForStart = nil
        guard now().timeIntervalSince(record.startedAt) <= Self.accidentalStart, let controls else { return }
        let players = record.players.filter { announcements[$0]?.state == .paused }
        guard !players.isEmpty else { return }
        Task {
            for player in players {
                Log.nowPlaying.notice("One at a time: \(app ?? "?", privacy: .public) stopped within \(Int(Self.accidentalStart), privacy: .public) s, resumed \(player.rawValue, privacy: .public)")
                _ = await controls.perform(.play, in: player)
            }
        }
    }

    private func pause(_ others: Set<NowPlayingSource>) async {
        for other in others {
            switch other {
            case .system: await service.perform(.pause)
            case .player(let player): _ = await controls?.perform(.pause, in: player)
            case .remembered: break
            }
        }
    }

    public func nextTrack() { Usage.note("media.next"); send(.nextTrack) }
    /// ±15 s as "jump to position ± 15 s": browsers ignore macOS's skip-15 command but accept a jump
    /// (tested on YouTube in Dia, normal and private windows, 2026-09-30), and every player takes a jump.
    public func skipBackward() { Usage.note("media.skip"); skip(by: -15) }
    public func skipForward() { Usage.note("media.skip"); skip(by: 15) }

    private func skip(by seconds: TimeInterval) {
        guard let item, let position = item.position(at: .now) else { return }
        let target = position + seconds
        seek(to: item.duration.map { min(target, $0) } ?? target)
    }

    /// Brings the playing app forward, like clicking it in the Dock: it also reopens a window you closed.
    /// Checked 2026-09-30: Spotify came forward in 0.17 s; with its window closed, the window came back (~0.8 s).
    /// For web media it's the browser (macOS doesn't say which tab).
    public func openSourceApp() {
        guard let bundleID = item?.sourceBundleIdentifier else { return }
        openApp(bundleID)
    }

    /// Tests record instead of opening real apps.
    @ObservationIgnored var openApp: (String) -> Void = { bundleID in
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    /// Jumps to `position` seconds. The next update confirms it (and re-syncs the lyrics).
    public func seek(to position: TimeInterval) {
        Usage.note("media.seek")
        if opensAppToPlay { return }
        let target = max(0, position)
        if case .player(let player) = source, let controls {
            Task { [weak self] in
                let sent = await controls.seek(to: target, in: player)
                self?.directControl(sent)
            }
        } else {
            Task { [service] in await service.seek(to: target) }
        }
    }
    public func previousTrack() { Usage.note("media.previous"); send(.previousTrack) }

    /// ⌘← in the full-screen player, as Apple Music does it: more than 3 s in, back to the start of the song; again
    /// (now at the start), the song before. A player that can't seek goes straight to the song before.
    public func restartOrPrevious() {
        if let position = item?.position(at: .now), position > 3, item?.supportsSeeking != false {
            seek(to: 0)
        } else {
            previousTrack()
        }
    }

    /// Which player macOS's Now Playing route reaches right now: the Now Playing app, while the island shows it.
    /// Nil while the island shows a player on its own (the route would reach the other, paused app).
    public var playerReachedThroughNowPlaying: ScriptablePlayer? {
        guard source == .system else { return nil }
        return ScriptablePlayer(bundleID: systemItem?.sourceBundleIdentifier)
    }

    /// The song Spotify's app announced last ("spotify:track:…"), for ★ (0.18.3): exactly the song Spotify is on, with
    /// no wait for its Web API to catch up after a song change.
    public var spotifyTrack: String? { announcements[.spotify]?.trackID }

    /// The music app ⌃ + volume keys turn (your ask, 2026-11-17: Spotify and a meeting in Dia at once): the one on
    /// screen if it's Music or Spotify; else whichever of them is playing in the background (its own announcements);
    /// nil when neither plays. Never a browser: those keep the Mac's volume.
    public var musicApp: ScriptablePlayer? {
        if let shown = ScriptablePlayer(bundleID: item?.sourceBundleIdentifier) { return shown }
        let playing = announcements.values.filter { $0.state == .playing }.map(\.player)
        return playing.contains(.spotify) ? .spotify : playing.first
    }

    /// Shuffle and repeat the way Control Center sets them (for Music; see `PlayerModesStore`).
    public func setShuffleThroughNowPlaying(_ on: Bool) async { await service.setShuffle(on) }
    public func setRepeatThroughNowPlaying(_ mode: RepeatMode) async { await service.setRepeat(mode) }

    /// Commands go where the island points: through macOS's Now Playing, or straight to Spotify/Music when
    /// the island shows it on its own (through macOS they'd reach the paused app instead).
    private func send(_ command: MediaCommand) {
        if opensAppToPlay { return }  // would reach the app now playing, not the kept video
        if case .player(let player) = source, let controls {
            Task { [weak self] in
                let sent = await controls.perform(command, in: player)
                self?.directControl(sent)
            }
        } else {
            Task { [service] in await service.perform(command) }
        }
    }

    private func directControl(_ sent: Bool) {
        failedReset?.cancel()
        directControlFailed = !sent
        guard !sent else { return }
        failedReset = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PlayerReachability.pause))
            guard !Task.isCancelled else { return }
            self?.directControlFailed = false
        }
    }

    // MARK: - Players

    /// Shows one of `choices` (a swipe on the Music tab, or a click on the other player's icon). Nothing you hear
    /// changes: the buttons just go to that player now.
    public func showPlayer(_ choice: NowPlayingSource) {
        guard choices.contains(choice), choice != source else { return }
        pin = (choice, now())
        Usage.note("nowPlaying.switchPlayer")
        switchAsked = true
        defer { switchAsked = false }
        reconsider()
    }

    /// One player along `choices`: +1 the next, -1 the one before. False at either end (the swipe springs back).
    @discardableResult
    public func switchPlayer(by step: Int) -> Bool {
        guard let at = choices.firstIndex(of: source), choices.indices.contains(at + step) else { return false }
        showPlayer(choices[at + step])
        return true
    }

    /// Which of `choices` are playing now, for the edge bars beside the song (lit while that player plays).
    public private(set) var playingChoices: Set<NowPlayingSource> = []

    /// The paused video macOS let go of (IINA, a browser), kept `RememberRules.keep` (your pick, 2026-12-11).
    private var remembered: (item: NowPlaying, at: Date)?
    private var rememberedExpiry: Task<Void, Never>?

    /// The kept video while it still plays or is fresh, and its app still runs.
    private var keptVideo: NowPlaying? {
        guard let remembered, keptIsAudible || RememberRules.isFresh(since: remembered.at, now: now()),
              let app = remembered.item.sourceBundleIdentifier, appIsRunning(app) else { return nil }
        return remembered.item
    }

    /// Apps making sound right now (the Sound page's list, from macOS's audio). It's how Brim knows a kept video
    /// still plays, and when it stops.
    @ObservationIgnored private var audibleApps: Set<String> = []

    private var keptIsAudible: Bool {
        remembered?.item.sourceBundleIdentifier.map(audibleApps.contains) ?? false
    }

    /// From `AppVolumesStore`: which apps make sound now.
    public func setAudibleApps(_ apps: Set<String>) {
        guard apps != audibleApps else { return }
        audibleApps = apps
        if let kept = remembered {
            if keptIsAudible, !kept.item.isPlaying {
                // It plays again (you pressed play in the browser while Spotify keeps Now Playing): its clock runs.
                var item = kept.item
                item.isPlaying = true
                item.playbackRate = 1
                item.timestamp = now()
                remembered = (item, now())
                rememberedExpiry?.cancel()
                // You pressed play in it: one at a time, as when macOS's Now Playing app starts.
                let app = item.sourceBundleIdentifier
                pauseOthersAfterStart(of: app, resuming: true) { [weak self] in self?.keptIsAudible == true }
            } else if !keptIsAudible, kept.item.isPlaying {
                startedAppStopped(kept.item.sourceBundleIdentifier)
                // It went quiet: frozen where it stopped, kept `RememberRules.keep` from now.
                remembered = (RememberRules.frozen(kept.item, at: now()), now())
                startRememberedExpiry()
            }
        }
        reconsider()
    }

    /// Whether the island shows a kept video: its page offers "Open … to play" instead of the controls.
    public var showingRemembered: Bool {
        if case .remembered = source { return true }
        return false
    }

    /// "Open … to play" instead of the controls: a kept video, or a Safari video whose player shows Brim no buttons
    /// (a private window, 2026-12-16). Play/pause brings the app forward; the other commands do nothing.
    public var opensAppToPlay: Bool {
        showingRemembered || item?.supportsPlayPause == false
    }

    /// Tests run without real apps; Brim asks macOS.
    @ObservationIgnored var appIsRunning: (String) -> Bool = { app in
        !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty
    }

    private func noteNowPlayingChange(from previous: NowPlaying?, to next: NowPlaying?) {
        if let next, next.sourceBundleIdentifier == remembered?.item.sourceBundleIdentifier {
            forgetRemembered()  // it's macOS's Now Playing app again: shown as usual
        }
        guard RememberRules.shouldRemember(leaving: previous, for: next), let previous,
              let app = previous.sourceBundleIdentifier else { return }
        // Still playing and still heard: kept running. Otherwise frozen where it was let go.
        if previous.isPlaying, audibleApps.contains(app) {
            remembered = (previous, now())
            rememberedExpiry?.cancel()
            Log.nowPlaying.notice("Kept the playing video: \(app, privacy: .public)")
            return
        }
        remembered = (RememberRules.frozen(previous, at: now()), now())
        Log.nowPlaying.notice("Kept the paused video: \(app, privacy: .public)")
        startRememberedExpiry()
    }

    private func startRememberedExpiry() {
        rememberedExpiry?.cancel()
        rememberedExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(RememberRules.keep))
            guard !Task.isCancelled, let self else { return }
            self.forgetRemembered()
            self.reconsider()
        }
    }

    /// The kept video's app while it's still on offer and making sound.
    private var keptPlayingApp: String? {
        guard keptIsAudible, let app = keptVideo?.sourceBundleIdentifier else { return nil }
        return app
    }

    private func forgetRemembered() {
        remembered = nil
        rememberedExpiry?.cancel()
        rememberedExpiry = nil
    }

    /// The player one step left (-1) or right (+1) of the one on screen, if there is one.
    public func neighbour(_ step: Int) -> NowPlayingSource? {
        guard let at = choices.firstIndex(of: source), choices.indices.contains(at + step) else { return nil }
        return choices[at + step]
    }

    /// A choice's app, for its icon and name.
    public func appBundleID(of choice: NowPlayingSource) -> String? {
        switch choice {
        case .system: systemItem?.sourceBundleIdentifier
        case .player(let player): player.rawValue
        case .remembered(let app): app
        }
    }

    public func appIcon(of choice: NowPlayingSource) -> NSImage? { Self.appIcon(for: appBundleID(of: choice)) }
    public func appName(of choice: NowPlayingSource) -> String? { Self.appName(for: appBundleID(of: choice)) }
    /// The app's own colour, from its icon (nil for icons without one).
    public func appTone(of choice: NowPlayingSource) -> NSColor? { AppTone.of(bundleID: appBundleID(of: choice)) }

    // MARK: - Events

    /// Internal so tests can feed events directly.
    func handle(_ event: NowPlayingEvent) {
        lastEventAt = .now
        switch event {
        case .item(let next):
            availability = .ready  // the helper sent something: it works
            // Empty only counts once it lasts: between songs Now Playing blanks for 0.1–0.4 s, and showing that made
            // the pill blink and the next song look like music starting (your report, 2026-10-02).
            if next == nil, systemItem != nil {
                if blankWait == nil { blankWait = Task { [weak self, blankHold] in
                    try? await Task.sleep(for: blankHold)
                    guard !Task.isCancelled, let self else { return }
                    self.blankWait = nil
                    if self.systemItem?.isPlaying == true { self.startedAppStopped(self.systemItem?.sourceBundleIdentifier) }
                    self.noteNowPlayingChange(from: self.systemItem, to: nil)
                    self.systemItem = nil
                    self.reconsider()
                } }
                return
            }
            blankWait?.cancel()
            blankWait = nil
            if let was = systemItem, was.isPlaying, let next, !next.isPlaying,
               next.sourceBundleIdentifier == was.sourceBundleIdentifier {
                startedAppStopped(was.sourceBundleIdentifier)
            }
            if let next, next.isPlaying, systemItem?.isPlaying != true
                || systemItem?.sourceBundleIdentifier != next.sourceBundleIdentifier {
                lastStart = (.system, now())
                // Not as Brim starts (it only learns what already plays) or after a blank: only a start you made.
                if let was = systemItem {
                    let app = next.sourceBundleIdentifier
                    // The video you paused, played again (same app, same title): a resume, not a tab starting on
                    // its own, so no waiting (your test, 2026-12-12: "it takes a second").
                    let resuming = (was.sourceBundleIdentifier == app && was.identity == next.identity)
                        || (remembered?.item.sourceBundleIdentifier == app && remembered?.item.identity == next.identity)
                    pauseOthersAfterStart(of: app, resuming: resuming) { [weak self] in
                        self?.systemItem?.isPlaying == true && self?.systemItem?.sourceBundleIdentifier == app
                    }
                }
            }
            noteNowPlayingChange(from: systemItem, to: next)
            systemItem = next
            if let next { askForSharperCover(next) }
            if let next, let cover = next.artwork { remember(cover, for: next.identity) }
            if let next, let player = ScriptablePlayer(bundleID: next.sourceBundleIdentifier) { learn(next, of: player) }
            reconsider()
        case .availability(let value):
            availability = value
            // The helper is down: what it showed can't be trusted any more. Spotify and Music announcements still
            // show (they don't need it); with nothing else, the pill steps away and the Music tab says why (+ Retry).
            if case .unavailable = value, systemItem != nil {
                blankWait?.cancel()
                blankWait = nil
                systemItem = nil
                reconsider()
            }
        case .helper(let status): helper = status
        }
    }

    /// What Spotify's Web API said as Brim started (0.18.2). Spotify announces itself only on its next change, so until
    /// then Brim couldn't know it was playing behind a paused tab. Its own announcement always wins over this.
    public func seed(_ announcement: PlayerAnnouncement) {
        guard announcements[announcement.player] == nil else { return }
        handle(announcement)
    }

    #if DEBUG
    /// Debug renders only: show `item` as if macOS's Now Playing had reported it.
    public func debugPretend(_ item: NowPlaying) { handle(.item(item)) }
    #endif

    /// What macOS's Now Playing says about Spotify or Music counts as that player's own state too (your repro,
    /// 2026-11-27): Spotify announces itself only on a change, so with Brim started while Spotify already played, a Dia
    /// video taking Now Playing and pausing left Brim on the paused tab, not knowing Spotify was still playing.
    /// The player's own announcements still come first: this only fills a gap or follows a change macOS saw.
    private func learn(_ item: NowPlaying, of player: ScriptablePlayer) {
        let state: PlayerAnnouncement.State = item.isPlaying ? .playing : .paused
        let known = announcements[player]
        guard known == nil || known?.state != state || known?.identity != item.identity else { return }
        var learned = PlayerAnnouncement(player: player, state: state, title: item.title, artist: item.artist,
                                         album: item.album, duration: item.duration, position: item.position(at: now()),
                                         date: now())
        if let known, known.identity == item.identity { learned.trackID = known.trackID }  // keeps its cover lookup
        announcements[player] = learned
    }

    /// Internal so tests can feed announcements directly.
    func handle(_ announcement: PlayerAnnouncement) {
        if announcement.state == .playing, announcements[announcement.player]?.state != .playing {
            lastStart = (.player(announcement.player), now())
        }
        announcements[announcement.player] = announcement
        reconsider()
    }

    /// Shows the source the rules pick. Coming back to macOS's Now Playing app is immediate (you just started
    /// it); leaving it waits `switchDelay`, then asks the rules again.
    private func reconsider() {
        let list = SourceRules.choices(system: systemItem, players: Array(announcements.values),
                                       remembered: keptVideo)
        if list != choices { choices = list }
        let playing = Set(list.filter { choice in
            switch choice {
            case .system: systemItem?.isPlaying == true
            case .player(let player): announcements[player]?.state == .playing
            case .remembered: keptIsAudible
            }
        })
        if playing != playingChoices { playingChoices = playing }
        // Your swipe's pick holds (no wait: you asked for it) until it's gone or another player starts.
        if let pin, SourceRules.keepsPin(pin.source, pinnedAt: pin.at, choices: list, lastStart: lastStart?.source,
                                         startedAt: lastStart?.at) {
            pendingSwitch?.cancel()
            pendingSwitch = nil
            if pin.source != source { directControlFailed = false }
            source = pin.source
            show()
            askPositionIfMissing()
            return
        }
        pin = nil
        let wanted = SourceRules.preferred(system: systemItem, players: Array(announcements.values), current: source,
                                               kept: keptVideo?.sourceBundleIdentifier, keptPlaying: keptPlayingApp)
        // The app already on screen, now through its own announcements (macOS's Now Playing moved to a paused tab):
        // nothing you can see changes, so nothing to wait for.
        let alreadyShown: Bool = {
            guard case .player(let player) = wanted else { return false }
            return ScriptablePlayer(bundleID: item?.sourceBundleIdentifier) == player
        }()
        if wanted == source || wanted == .system || alreadyShown {
            pendingSwitch?.cancel()
            pendingSwitch = nil
            if wanted != source { directControlFailed = false }
            source = wanted
        } else if pendingSwitch == nil {
            pendingSwitch = Task { [weak self, switchDelay] in
                try? await Task.sleep(for: switchDelay)
                guard !Task.isCancelled, let self else { return }
                self.pendingSwitch = nil
                self.source = SourceRules.preferred(system: self.systemItem, players: Array(self.announcements.values),
                                                    current: self.source, kept: self.keptVideo?.sourceBundleIdentifier,
                                                    keptPlaying: self.keptPlayingApp)
                self.show()
                self.askPositionIfMissing()
            }
        }
        show()
    }

    private func show() {
        let next: NowPlaying?
        switch source {
        case .system:
            next = systemItem
        case .player(let player):
            let announcement = announcements[player]
            if let announcement { askForCover(announcement) }
            next = announcement?.nowPlaying(artwork: announcement.flatMap { covers[$0.identity] }) ?? systemItem
        case .remembered:
            next = keptVideo ?? systemItem
        }
        // Another app that starts playing over music on screen replaces it only once it has played `switchDelay`:
        // a Dia tab plays for under a second on its own and macOS hands it Now Playing (15:40 on 2026-10-02, "A site
        // is playing media" took your Spotify song's place for 1.7 s). A video you start keeps playing, so it shows.
        if !switchAsked, let next, let item, next.isPlaying, item.isPlaying, let app = next.sourceBundleIdentifier,
           app != item.sourceBundleIdentifier {
            if newcomer?.app != app {
                newcomer = (app, now())
                newcomerCheck?.cancel()
                newcomerCheck = nil
            }
            if let since = newcomer?.since, now().timeIntervalSince(since) < Self.seconds(switchDelay) - 0.01 {
                if newcomerCheck == nil {
                    newcomerCheck = Task { [weak self, switchDelay] in
                        try? await Task.sleep(for: switchDelay)
                        guard !Task.isCancelled, let self else { return }
                        self.newcomerCheck = nil
                        if self.newcomer != nil { self.show() }  // still playing? then it shows now
                    }
                }
                return
            }
        }
        if let waiting = newcomer, next?.sourceBundleIdentifier != waiting.app {
            let played = Int(now().timeIntervalSince(waiting.since) * 1000)
            Log.nowPlaying.notice("Kept the music on screen: \(waiting.app, privacy: .public) played for \(played, privacy: .public) ms")
        }
        newcomer = nil
        newcomerCheck?.cancel()
        newcomerCheck = nil
        apply(next)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
    }

    /// Music doesn't announce its position; ask it once, so the progress bar and lyrics have a place to start.
    private func askPositionIfMissing() {
        guard case .player(let player) = source, announcements[player]?.position == nil, let controls else { return }
        Task { [weak self] in
            guard let answer = await controls.position(of: player), let self,
                  self.source == .player(player), var latest = self.announcements[player] else { return }
            latest.position = answer.seconds
            latest.date = .now
            self.announcements[player] = latest
            self.show()
        }
    }

    /// Spotify shown on its own (macOS's Now Playing is on another app, 9 minutes once on 2026-10-02): its announcements
    /// carry no cover, so Brim asks Spotify's Web API, once per song (0.17.3, your OK). ~0.4 s; ~1.5 s the first time
    /// after launch, while the sign-in renews.
    private func askForCover(_ announcement: PlayerAnnouncement) {
        let identity = announcement.identity
        guard let coverSource, announcement.state != .stopped, let uri = announcement.trackID,
              covers[identity] == nil, !coversAsked.contains(identity) else { return }
        if coversAsked.count >= 200 { coversAsked.removeAll() }  // a few hours of songs is plenty
        coversAsked.insert(identity)
        coversComing.insert(identity)
        let asked = Date()
        Task { [weak self] in
            let cover = await coverSource.cover(forTrack: uri)
            guard let self else { return }
            self.coversComing.remove(identity)
            guard let cover else { return }
            Log.nowPlaying.notice("Cover from Spotify's Web API in \(Int(Date().timeIntervalSince(asked) * 1000), privacy: .public) ms")
            self.remember(cover, for: identity)
            if case .player = self.source, self.item?.identity == identity { self.show() }
        }
    }

    /// Quick retries (5 s apart) for a video's sharp cover before they slow to every 30 s.
    static let quickCoverTries = 24

    /// A video with a small cover (YouTube in Dia: 150 × 83): asks `videoCovers` once for YouTube's own still.
    private func askForSharperCover(_ next: NowPlaying) {
        guard let videoCovers, let app = next.sourceBundleIdentifier, let cover = next.artwork,
              let pixels = Self.pixels(of: cover), max(pixels.width, pixels.height) < CoverFit.small,
              MediaKind.of(app: app, pixels: pixels) == .webVideo,
              sharperCovers[next.identity] == nil, !sharperAsked.contains(next.identity) else { return }
        if sharperAsked.count >= 100 { sharperAsked.removeAll() }
        sharperAsked.insert(next.identity)
        let identity = next.identity, title = next.title, asked = Date()
        Task { [weak self] in
            guard let sharp = await videoCovers.cover(title: title, app: app) else {
                // Not found this time (macOS still asking you about Dia, or a mini-player video Dia hasn't put in its
                // history yet: about a minute, your test 2026-12-13): every 5 s for 2 minutes, then every 30 s up to 5.
                let tries = self?.sharperTries[identity, default: 0] ?? 0
                try? await Task.sleep(for: .seconds(tries < Self.quickCoverTries ? 5 : 30))
                guard let self, self.sharperTries[identity, default: 0] < Self.quickCoverTries + 6 else { return }
                self.sharperTries[identity, default: 0] += 1
                self.sharperAsked.remove(identity)
                if let item = self.systemItem, item.identity == identity { self.askForSharperCover(item) }
                return
            }
            guard let self else { return }
            Log.nowPlaying.notice("Sharper video cover in \(Int(Date().timeIntervalSince(asked) * 1000), privacy: .public) ms")
            if self.sharperCovers.count >= 8 { self.sharperCovers.removeAll() }
            self.sharperCovers[identity] = sharp
            if self.item?.identity == identity { self.show() }
        }
    }

    static func pixels(of data: Data) -> CGSize? {
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = props[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    private func remember(_ cover: Data, for identity: TrackIdentity) {
        if covers.count >= 8, covers[identity] == nil { covers.removeAll() }  // a few songs is plenty
        covers[identity] = cover
    }

    private func apply(_ next: NowPlaying?) {
        let previous = item
        // A pause report a moment old would step the progress bar and lyrics back (your video, 2026-10-07).
        var next = next.map { PauseRules.settled($0, after: previous, at: now()) }
        if let identity = next?.identity, let sharp = sharperCovers[identity] { next?.artwork = sharp }
        item = next
        pendingIsPlaying = nil
        island.setMedia(Self.presence(of: next, current: island.media))

        updateCover(for: next, songChanged: next?.identity != previous?.identity)
        if next?.sourceBundleIdentifier != previous?.sourceBundleIdentifier {
            sourceIcon = Self.appIcon(for: next?.sourceBundleIdentifier)
            sourceName = Self.appName(for: next?.sourceBundleIdentifier)
            Log.nowPlaying.notice("On screen: \(next?.sourceBundleIdentifier ?? "nothing", privacy: .public)")
        }
        // Music never widens the island (0.17.4, your pick, like the iPhone's Dynamic Island): music starting shows the
        // pill if you keep music visible, a song change turns its cover (decision 12), and the title is in the open island.
    }

    /// Why Brim can't see what's playing (the helper keeps stopping, or is missing), or nil when it can.
    public var unavailableReason: String? {
        if case .unavailable(let reason) = availability { return reason }
        return nil
    }

    /// Retry now (the Music tab's button): the helper starts again without waiting out its backoff.
    public func retryHelper() {
        availability = .starting
        service.retryNow()
    }

    /// How long a new song keeps the last cover while its own is on the way, so the pill flips once, to the right one.
    static let artworkWait: Duration = .milliseconds(500)
    /// The same while Spotify's Web API fetches it (0.17.3): ~0.4 s, ~1.5 s the first time after launch.
    static let fetchedArtworkWait: Duration = .seconds(2)

    private func updateCover(for next: NowPlaying?, songChanged: Bool) {
        let cover = next?.artwork
        // Already waiting for this song's cover: the same song again without it (a position update, another app's
        // Now Playing changing) changes nothing; before, it showed the placeholder early, and the pill flipped twice.
        if cover == nil, let next, waitingCoverFor == next.identity { return }
        coverWait?.cancel()
        waitingCoverFor = nil
        guard cover != shownCover else { return }
        if songChanged, cover == nil, shownCover != nil, !switchAsked, let next {
            let wait = coversComing.contains(next.identity) ? Self.fetchedArtworkWait : Self.artworkWait
            waitingCoverFor = next.identity
            coverWait = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self else { return }
                self.waitingCoverFor = nil
                guard self.item?.identity == next.identity else { return }
                self.showCover(self.item?.artwork)
            }
        } else {
            showCover(cover)
        }
    }

    private func showCover(_ cover: Data?) {
        guard cover != shownCover else { return }
        shownCover = cover
        artwork = cover.flatMap { NSImage(data: $0) }
        artworkPixels = cover.flatMap(Self.pixels(of:))
        let image = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        artworkColors = image.map { ArtworkPalette.colors(of: $0, count: 4) } ?? []
        artworkTint = artworkColors.first
        artworkVersion += 1
    }

    /// Playing, paused (keeping the moment it was first paused, for the 1-minute pill rule), or nothing.
    private static func presence(of item: NowPlaying?, current: MediaPresence) -> MediaPresence {
        guard let item else { return .none }
        if item.isPlaying { return .playing }
        if case .paused = current { return current }
        return .paused(since: .now)
    }

    private static func appName(for bundleID: String?) -> String? {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private static func appIcon(for bundleID: String?) -> NSImage? {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
