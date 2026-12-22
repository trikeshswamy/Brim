import AppKit
import Foundation
import Testing
@testable import BrimCore
@testable import BrimFeatures

/// The Music tab's player swipe (your pick, 2026-11-26, Option A; built 2026-12-10): a lecture in Dia and Spotify at
/// once, and a swipe picks which one the island shows and its buttons reach. Nothing you hear changes on a swipe.
struct PlayerSwipeTests {
    private func make() -> (NowPlayingStore, FakeNowPlayingService, FakePlayerControls) {
        let service = FakeNowPlayingService()
        let controls = FakePlayerControls(nil)
        let store = NowPlayingStore(service: service, island: IslandCoordinator(), controls: controls,
                                    switchDelay: .milliseconds(20))
        return (store, service, controls)
    }
    private func lecture(playing: Bool) -> NowPlaying {
        NowPlaying(title: "Week 9 lecture", bundleIdentifier: "company.thebrowser.dia", isPlaying: playing,
                   duration: 3600, elapsed: 600, timestamp: .now)
    }
    private func spotify(_ state: PlayerAnnouncement.State) -> PlayerAnnouncement {
        PlayerAnnouncement(player: .spotify, state: state, title: "Easy", artist: "Sam Rowe", album: "Easy",
                           duration: 214, position: 30, date: .now)
    }
    private func waitFor(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func choicesListTheNowPlayingAppThenPlayersOnTheirOwn() {
        let spotifyShown = NowPlaying(title: "Easy", bundleIdentifier: "com.spotify.client", isPlaying: true,
                                      timestamp: .now)
        #expect(SourceRules.choices(system: lecture(playing: true), players: [spotify(.paused)])
                == [.system, .player(.spotify)])
        // Spotify already is macOS's Now Playing app: one player, not two.
        #expect(SourceRules.choices(system: spotifyShown, players: [spotify(.playing)]) == [.system])
        // Spotify quit (stopped): nothing to swipe to.
        #expect(SourceRules.choices(system: lecture(playing: true), players: [spotify(.stopped)]) == [.system])
        #expect(SourceRules.choices(system: nil, players: []) == [])
    }

    @Test func aSwipeShowsTheOtherPlayerAtOnceAndItsButtonsGoThere() async {
        let (store, service, controls) = make()
        store.handle(spotify(.paused))
        store.handle(.item(lecture(playing: true)))
        await waitFor { store.choices.count == 2 }
        #expect(store.source == .system)
        #expect(store.switchPlayer(by: 1))
        #expect(store.source == .player(.spotify))   // no wait: you asked for it
        #expect(store.item?.title == "Easy")
        store.togglePlayPause()
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.commands == ["togglePlayPause → spotify"])
        #expect(service.performed == [.pause])        // one plays at a time: the lecture paused first (2026-12-12)
        #expect(!store.switchPlayer(by: 1))           // the last one: springs back
        #expect(store.switchPlayer(by: -1))
        #expect(store.source == .system)
    }

    @Test func playingTheSwipedPlayerKeepsItAnotherStartEndsIt() async {
        let (store, _, _) = make()
        store.handle(spotify(.paused))
        store.handle(.item(lecture(playing: true)))
        await waitFor { store.choices.count == 2 }
        store.showPlayer(.player(.spotify))
        store.handle(spotify(.playing))               // you pressed play on it: both play now
        await waitFor { false }                       // give the rules every chance to switch back
        #expect(store.source == .player(.spotify))
        store.handle(.item(lecture(playing: false)))  // the lecture pauses…
        store.handle(.item(lecture(playing: true)))   // …and you start it again: the one started last wins
        await waitFor { store.source == .system }
        #expect(store.source == .system)
    }

    @Test func aPlayerThatGoesAwayEndsTheSwipe() async {
        let (store, _, _) = make()
        store.handle(spotify(.paused))
        store.handle(.item(lecture(playing: true)))
        await waitFor { store.choices.count == 2 }
        store.showPlayer(.player(.spotify))
        store.handle(spotify(.stopped))               // Spotify quit
        await waitFor { store.source == .system }
        #expect(store.source == .system)
        #expect(store.choices == [.system])
    }

    @Test func keepsPinRule() {
        let t0 = Date(timeIntervalSince1970: 0), later = t0.addingTimeInterval(5)
        let both: [NowPlayingSource] = [.system, .player(.spotify)]
        #expect(SourceRules.keepsPin(.player(.spotify), pinnedAt: t0, choices: both, lastStart: .system, startedAt: t0.addingTimeInterval(-1)))
        #expect(!SourceRules.keepsPin(.player(.spotify), pinnedAt: t0, choices: both, lastStart: .system, startedAt: later))
        #expect(SourceRules.keepsPin(.player(.spotify), pinnedAt: t0, choices: both, lastStart: .player(.spotify), startedAt: later))
        #expect(!SourceRules.keepsPin(.player(.music), pinnedAt: t0, choices: both, lastStart: nil, startedAt: nil))
    }

    // MARK: - A paused video macOS let go of (your report and pick 1, 2026-12-11)

    private func iina(playing: Bool) -> NowPlaying {
        NowPlaying(title: "Lecture 9", bundleIdentifier: "com.colliderli.iina", isPlaying: playing,
                   duration: 5400, elapsed: 2472, timestamp: .now)
    }
    private func spotifyItem() -> NowPlaying {
        NowPlaying(title: "Easy", bundleIdentifier: "com.spotify.client", isPlaying: true, duration: 214, elapsed: 30,
                   timestamp: .now)
    }

    @Test func onlyAVideoBrimCantReachIsKept() {
        #expect(RememberRules.shouldRemember(leaving: iina(playing: false), for: spotifyItem()))
        #expect(RememberRules.shouldRemember(leaving: iina(playing: false), for: nil))
        #expect(RememberRules.shouldRemember(leaving: iina(playing: true), for: spotifyItem()))   // still playing: kept too
        #expect(!RememberRules.shouldRemember(leaving: iina(playing: false), for: iina(playing: true)))  // same app
        var pausedSpotify = spotifyItem()
        pausedSpotify.isPlaying = false
        #expect(!RememberRules.shouldRemember(leaving: pausedSpotify, for: lecture(playing: true)))  // Brim knows Spotify
        #expect(!RememberRules.shouldRemember(leaving: nil, for: spotifyItem()))
    }

    @Test @MainActor func resumingSpotifyKeepsThePausedVideoOneSwipeAway() async {
        let (store, service, _) = make()
        store.appIsRunning = { _ in true }
        var opened: [String] = []
        store.openApp = { opened.append($0) }
        store.handle(.item(iina(playing: false)))
        store.handle(.item(spotifyItem()))
        await waitFor { store.choices.count == 2 }
        #expect(store.choices == [.system, .remembered("com.colliderli.iina")])
        #expect(!store.playingChoices.contains(.remembered("com.colliderli.iina")))  // its edge bar: paused white
        #expect(store.switchPlayer(by: 1))
        #expect(store.showingRemembered)
        #expect(store.item?.title == "Lecture 9")
        #expect(store.item?.isPlaying == false)
        store.togglePlayPause()
        store.nextTrack()
        store.seek(to: 10)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(opened == ["com.colliderli.iina"])   // play brings IINA forward…
        #expect(service.performed.isEmpty)           // …and nothing reaches Spotify
        #expect(service.seeks.isEmpty)
        // You press play in IINA: it's macOS's Now Playing app again, shown as usual, kept copy gone.
        store.handle(.item(iina(playing: true)))
        await waitFor { store.source == .system && store.item?.isPlaying == true }
        #expect(store.choices == [.system, .player(.spotify)])   // Spotify still plays; no kept copy
        #expect(!store.showingRemembered)
    }

    @Test @MainActor func theKeptVideoGoesAfterThirtyMinutesOrWhenItsAppQuits() async {
        let (store, _, _) = make()
        var clock = Date()
        store.now = { clock }
        var running = true
        store.appIsRunning = { _ in running }
        store.handle(.item(iina(playing: false)))
        store.handle(.item(spotifyItem()))
        await waitFor { store.choices.count == 2 }
        clock += 29 * 60
        store.handle(.item(spotifyItem()))
        #expect(store.choices.count == 2)
        clock += 2 * 60   // 31 minutes
        store.handle(.item(spotifyItem()))
        #expect(store.choices == [.system])
        // Again, then IINA quits.
        clock += 60
        store.handle(.item(iina(playing: false)))
        store.handle(.item(spotifyItem()))
        await waitFor { store.choices.count == 2 }
        running = false
        store.handle(.item(spotifyItem()))
        #expect(store.choices == [.system])
    }

    // MARK: - A video still playing when Spotify resumes (your recording, 2026-12-12)

    private let iinaID = "com.colliderli.iina"

    @Test @MainActor func resumingSpotifyOverAPlayingVideoKeepsItLitAndOneSwipeAway() async {
        let (store, _, _) = make()
        store.appIsRunning = { _ in true }
        store.setAudibleApps([iinaID, "com.spotify.client"])
        store.handle(.item(iina(playing: true)))
        store.handle(.item(spotifyItem()))           // Spotify takes Now Playing; IINA plays on
        await waitFor { store.choices.count == 2 }
        #expect(store.choices == [.system, .remembered(iinaID)])
        #expect(store.playingChoices.contains(.remembered(iinaID)))   // its edge bar lit
        #expect(store.switchPlayer(by: 1))
        #expect(store.item?.title == "Lecture 9")
        #expect(store.isPlaying)                                       // "Playing in IINA", "Open IINA"
    }

    @Test @MainActor func pausingTheSongShowsTheVideoStillPlayingThenItStaysWhenPaused() async {
        let (store, _, _) = make()
        store.appIsRunning = { _ in true }
        store.setAudibleApps([iinaID, "com.spotify.client"])
        store.handle(.item(iina(playing: true)))
        store.handle(.item(spotifyItem()))
        await waitFor { store.choices.count == 2 }
        #expect(store.source == .system)
        var paused = spotifyItem()
        paused.isPlaying = false
        store.handle(.item(paused))                  // you pause Spotify: the video is what you hear
        store.setAudibleApps([iinaID])
        await waitFor { store.source == .remembered(iinaID) }
        #expect(store.source == .remembered(iinaID))
        #expect(store.isPlaying)
        store.setAudibleApps([])                     // you pause it in IINA: it stays, paused, clock frozen
        await waitFor { false }
        #expect(store.source == .remembered(iinaID))
        #expect(!store.isPlaying)
        #expect(!store.playingChoices.contains(.remembered(iinaID)))
    }

    @Test @MainActor func aQuietVideoIsKeptFrozenAsBefore() async {
        let (store, _, _) = make()
        store.appIsRunning = { _ in true }
        store.handle(.item(iina(playing: true)))     // macOS says playing, but nothing is heard from it
        store.handle(.item(spotifyItem()))
        await waitFor { store.choices.count == 2 }
        #expect(!store.playingChoices.contains(.remembered(iinaID)))
    }

    @Test @MainActor func pausingSendsOnlyThePauseAndAKeptVideoIsLeftAlone() async {
        let (store, service, controls) = make()
        store.appIsRunning = { _ in true }
        store.setAudibleApps([iinaID])
        store.handle(.item(iina(playing: true)))
        var paused = spotifyItem()
        paused.isPlaying = false
        store.handle(.item(paused))                  // Spotify is Now Playing, paused; IINA still plays, kept
        await waitFor { store.source == .remembered(iinaID) }   // the island moved to what you hear
        store.showPlayer(.system)                    // you swipe back to Spotify…
        #expect(store.source == .system)
        store.togglePlayPause()                      // …and play it: IINA can't be reached, so nothing else is sent
        try? await Task.sleep(for: .milliseconds(50))
        #expect(service.performed == [.togglePlayPause])
        #expect(await controls.commands.isEmpty)
    }

    @Test @MainActor func resumingTheVideoInItsAppPausesSpotify() async {
        let (store, _, controls) = make()
        store.handle(.item(lecture(playing: false)))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))   // you press play in Dia
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.commands == ["pause → spotify"])
    }

    @Test @MainActor func resumingTheKeptVideoInItsAppPausesSpotifyToo() async {
        let (store, _, controls) = make()
        store.appIsRunning = { _ in true }
        store.handle(.item(iina(playing: false)))
        store.handle(.item(spotifyItem()))            // Spotify takes Now Playing; the paused video is kept
        store.handle(spotify(.playing))
        await waitFor { store.choices.count == 2 }
        store.setAudibleApps(["com.spotify.client", iinaID])   // play in IINA; macOS keeps Spotify as Now Playing
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.commands == ["pause → spotify"])
    }

    @Test @MainActor func resumingThePausedVideoPausesSpotifyAtOnce() async {
        let service = FakeNowPlayingService()
        let controls = FakePlayerControls(nil)
        let store = NowPlayingStore(service: service, island: IslandCoordinator(), controls: controls,
                                    switchDelay: .seconds(5))   // a stranger would wait 5 s here
        store.handle(.item(lecture(playing: false)))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))   // the same lecture, played again
        for _ in 0..<100 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.commands == ["pause → spotify"])
    }

    /// A video started by accident and stopped within 5 s: Spotify, paused for it, plays again (1.0 list, 2026-12-14).
    @Test @MainActor func aVideoStoppedWithinFiveSecondsBringsSpotifyBack() async {
        let (store, _, controls) = make()
        store.handle(.item(lecture(playing: false)))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))     // you play the video by accident
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        store.handle(spotify(.paused))                  // Spotify says it paused
        store.handle(.item(lecture(playing: false)))    // you stop the video at once
        for _ in 0..<200 where await controls.commands.count < 2 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.commands == ["pause → spotify", "play → spotify"])
    }

    @Test @MainActor func aVideoWatchedLongerThanFiveSecondsLeavesSpotifyPaused() async {
        let (store, _, controls) = make()
        var clock = Date.now
        store.now = { clock }
        store.handle(.item(lecture(playing: false)))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        store.handle(spotify(.paused))
        clock = clock.addingTimeInterval(6)             // you watched for 6 s: meant
        store.handle(.item(lecture(playing: false)))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(await controls.commands == ["pause → spotify"])
    }

    @Test @MainActor func spotifyYouPlayedAgainYourselfIsLeftAlone() async {
        let (store, _, controls) = make()
        store.handle(.item(lecture(playing: false)))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))
        for _ in 0..<200 where await controls.commands.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        store.handle(spotify(.playing))                 // you pressed play in Spotify yourself
        store.handle(.item(lecture(playing: false)))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(await controls.commands == ["pause → spotify"])
    }

    @Test @MainActor func aTabPlayingForAMomentOrBrimStartingPausesNothing() async {
        let service = FakeNowPlayingService()
        let controls = FakePlayerControls(nil)
        let store = NowPlayingStore(service: service, island: IslandCoordinator(), controls: controls,
                                    switchDelay: .milliseconds(150))
        store.handle(spotify(.playing))
        store.handle(.item(lecture(playing: true)))   // Brim starting: both already played
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await controls.commands.isEmpty)
        store.handle(.item(lecture(playing: false)))
        store.handle(.item(lecture(playing: true)))   // a tab plays for a moment…
        store.handle(.item(lecture(playing: false)))  // …and stops before 150 ms
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await controls.commands.isEmpty)
    }

    private struct FakeVideoCovers: VideoCoverService {
        let data: Data
        func cover(title: String, app: String) async -> Data? { data }
    }

    private static func jpeg(_ width: Int, _ height: Int) -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        image.addRepresentation(rep)
        return rep.representation(using: .jpeg, properties: [:])!
    }

    @Test @MainActor func aSmallVideoCoverIsSwappedForTheSharpOne() async {
        let (store, _, _) = make()
        store.videoCovers = FakeVideoCovers(data: Self.jpeg(1280, 720))
        var video = lecture(playing: true)        // a lecture in Dia
        video.artwork = Self.jpeg(150, 83)
        store.handle(.item(video))
        await waitFor { store.artworkPixels?.width == 1280 }
        #expect(store.artworkPixels == CGSize(width: 1280, height: 720))
        var song = spotifyItem()
        song.artwork = Self.jpeg(640, 640)
        store.handle(.item(song))                     // a big cover: nothing asked, shown as it is
        await waitFor { store.artworkPixels?.width == 640 }
        #expect(store.artworkPixels == CGSize(width: 640, height: 640))
    }

    @Test func aPauseRepeatingWhereTheSongResumedIsOldNews() {
        let t0 = Date(timeIntervalSince1970: 1000), later = t0.addingTimeInterval(12)
        let playing = NowPlaying(title: "Easy", bundleIdentifier: "com.spotify.client", isPlaying: true,
                                 duration: 214, elapsed: 2, timestamp: t0, playbackRate: 1)
        var stale = playing
        stale.isPlaying = false
        stale.playbackRate = 0
        stale.timestamp = later                       // still says 0:02, the resume point
        #expect(PauseRules.settled(stale, after: playing, at: later).elapsed == 14)
        var seeked = stale
        seeked.elapsed = 1                            // a different time, far back: you went back; shown as said
        #expect(PauseRules.settled(seeked, after: playing, at: later).elapsed == 1)
    }

    // MARK: - Your swipe isn't held back (your recording, 2026-12-11: 1.07 s late, cover 0.5 s later)

    @Test @MainActor func swipingBetweenTwoPlayingPlayersShowsTheSongAndCoverAtOnce() async {
        let service = FakeNowPlayingService()
        let store = NowPlayingStore(service: service, island: IslandCoordinator(), controls: FakePlayerControls(nil),
                                    switchDelay: .seconds(1))   // the real wait
        var lecture = lecture(playing: true)
        lecture.artwork = Data([1, 2, 3])
        store.handle(spotify(.playing))
        store.handle(.item(lecture))
        await waitFor { store.choices.count == 2 && store.source == .system && store.item?.title == "Week 9 lecture" }
        #expect(store.switchPlayer(by: 1))
        #expect(store.item?.title == "Easy")       // same moment, not 1 s later
        #expect(store.artwork == nil)              // Spotify's cover isn't known: the placeholder, not the lecture's
        #expect(store.switchPlayer(by: -1))
        #expect(store.item?.title == "Week 9 lecture")
    }

    @Test func theLandingCarriesTheFingersSpeedButNeverFlies() {
        #expect(PlayerPaging.initialVelocity(speed: 0) == 0)
        #expect(PlayerPaging.initialVelocity(speed: -72) == 2)
        #expect(PlayerPaging.initialVelocity(speed: 5000) == 8)
    }
}
