import AppKit
import SwiftUI
import Testing
@testable import BrimCore
@testable import BrimFeatures

@MainActor
private final class FakeAppAudio: AppAudioService {
    var onChange: (() -> Void)?
    var list: [AudioApp] = []
    var permission: AppAudioAccess = .allowed
    var grants = true
    var result: AppGainResult = .done
    private(set) var gains: [(String, Float)] = []
    private(set) var asked = 0
    func start() {}
    func apps() -> [AudioApp] { list }
    func access() -> AppAudioAccess { permission }
    func requestAccess() async -> Bool {
        asked += 1
        permission = grants ? .allowed : .denied
        return grants
    }
    func setGain(_ gain: Float, for app: AudioApp) -> AppGainResult {
        gains.append((app.bundleID, gain))
        return result
    }
}

private actor SpotifyVolume: PlayerControlsService {
    var volume: Int? = 70
    private(set) var sent: [Int] = []
    func modes(of player: ScriptablePlayer, track: String?) async -> PlayerModes? { nil }
    func setShuffle(_ on: Bool, in player: ScriptablePlayer) async -> Bool { false }
    func setRepeat(_ mode: RepeatMode, in player: ScriptablePlayer) async -> Bool { false }
    func setFavorite(_ on: Bool, in player: ScriptablePlayer, track: String?) async -> Bool { false }
    func perform(_ command: MediaCommand, in player: ScriptablePlayer) async -> Bool { false }
    func seek(to position: TimeInterval, in player: ScriptablePlayer) async -> Bool { false }
    func position(of player: ScriptablePlayer) async -> (seconds: Double, roundTrip: TimeInterval)? { nil }
    func appVolume(in player: ScriptablePlayer) async -> Int? { volume }
    func setAppVolume(_ level: Int, in player: ScriptablePlayer) async -> Bool {
        sent.append(level)
        volume = level
        return true
    }
}

/// The Sound page's levels (2026-12-11): Spotify and Music through their own volume, every other app through a tap
/// only while it's under 100% or muted, your levels kept.
@MainActor
struct AppVolumesStoreTests {
    private static let dia = "company.thebrowser.dia"
    private static let iina = "com.colliderli.iina"
    private static let spotify = "com.spotify.client"

    private func make(_ apps: [AudioApp]) -> (AppVolumesStore, FakeAppAudio, SpotifyVolume, UserDefaults) {
        let defaults = UserDefaults(suiteName: "AppVolumesStoreTests.\(UUID().uuidString)")!
        let audio = FakeAppAudio()
        audio.list = apps
        let controls = SpotifyVolume()
        let store = AppVolumesStore(service: audio, players: controls, defaults: defaults, own: "com.theojones.Brim")
        store.start()
        return (store, audio, controls, defaults)
    }

    @Test func playingAppsFirstAndBrimNeverShows() {
        let (store, _, _, _) = make([
            AudioApp(bundleID: "com.tinyspeck.slackmacgap", processes: [1], isPlaying: false),
            AudioApp(bundleID: Self.dia, processes: [2, 3], isPlaying: true),
            AudioApp(bundleID: "com.theojones.Brim", processes: [4], isPlaying: true),
        ])
        // Slack is quiet, untouched and not a media app: not shown. Brim: never.
        #expect(store.rows.map(\.bundleID) == [Self.dia])
    }

    /// Open media apps keep their row while quiet (your pick, 2026-12-14), even with no sound connection yet.
    @Test func openMediaAppsShowWhileQuiet() {
        let defaults = UserDefaults(suiteName: "AppVolumesStoreTests.\(UUID().uuidString)")!
        let audio = FakeAppAudio()
        audio.list = [AudioApp(bundleID: Self.iina, processes: [1], isPlaying: false),
                      AudioApp(bundleID: "com.tinyspeck.slackmacgap", processes: [2], isPlaying: false)]
        let store = AppVolumesStore(service: audio, players: SpotifyVolume(), defaults: defaults, own: "x",
                                    running: { [Self.spotify, Self.iina, "com.tinyspeck.slackmacgap", "com.apple.finder"] })
        store.start()
        // Spotify is open but has no sound connection; IINA has one, quiet. Slack and Finder aren't media apps.
        #expect(Set(store.rows.map(\.bundleID)) == [Self.spotify, Self.iina])
        #expect(store.rows.allSatisfy { !$0.playing })
    }

    /// A quiet media app's level is kept, then applied the moment it plays (macOS has nothing to turn down before).
    @Test func aQuietAppsLevelAppliesWhenItPlays() async {
        let defaults = UserDefaults(suiteName: "AppVolumesStoreTests.\(UUID().uuidString)")!
        let audio = FakeAppAudio()
        let store = AppVolumesStore(service: audio, players: SpotifyVolume(), defaults: defaults, own: "x",
                                    running: { [Self.dia] })
        store.start()
        #expect(store.rows.map(\.bundleID) == [Self.dia])
        store.setLevel(0.5, for: Self.dia)
        #expect(audio.gains.isEmpty)                    // nothing to turn down yet
        #expect(store.rows.first?.level == 0.5)         // the bar stays where you put it
        audio.list = [AudioApp(bundleID: Self.dia, processes: [7], isPlaying: true)]
        store.refresh()
        #expect(audio.gains.map(\.0) == [Self.dia])
        #expect(audio.gains.first?.1 == AppVolumeRules.gain(level: 0.5, muted: false))
    }

    @Test func turningDiaDownTapsItAndFullLetsGo() {
        let (store, audio, _, defaults) = make([AudioApp(bundleID: Self.dia, processes: [2], isPlaying: true)])
        store.setLevel(0.5, for: Self.dia)
        #expect(audio.gains.last?.0 == Self.dia)
        #expect(audio.gains.last?.1 == 0.25)  // the middle of the bar sounds like half
        #expect((defaults.dictionary(forKey: AppVolumesStore.levelsKey) as? [String: Double])?[Self.dia] == 0.5)
        store.setLevel(1, for: Self.dia)
        #expect(audio.gains.last?.1 == 1)
        #expect((defaults.dictionary(forKey: AppVolumesStore.levelsKey) as? [String: Double])?[Self.dia] == nil)
    }

    @Test func aQuietAppYouTurnedDownStaysListedAndIsKeptWhenItPlaysAgain() {
        let (store, audio, _, _) = make([AudioApp(bundleID: Self.dia, processes: [2], isPlaying: true)])
        store.setLevel(0.4, for: Self.dia)
        audio.list = [AudioApp(bundleID: Self.dia, processes: [2], isPlaying: false)]
        store.refresh()
        #expect(store.rows.first?.playing == false)
        #expect(store.rows.first?.level == 0.4)
        audio.list = [AudioApp(bundleID: Self.dia, processes: [2, 9], isPlaying: true)]  // a new helper
        store.refresh()
        #expect(audio.gains.last?.1 == Float(0.4 * 0.4))
    }

    @Test func theFirstTimeBrimAsksAndNothingChanges() async throws {
        let (store, audio, _, _) = make([AudioApp(bundleID: Self.dia, processes: [2], isPlaying: true)])
        audio.permission = .notAsked
        store.setLevel(0.3, for: Self.dia)
        #expect(store.asking == Self.dia)
        #expect(audio.gains.isEmpty)
        #expect(store.rows.first?.level == 1)
        store.allow()
        for _ in 0..<50 where store.asking != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(audio.asked == 1)
        #expect(store.asking == nil)
        store.setLevel(0.3, for: Self.dia)
        #expect(audio.gains.last?.0 == Self.dia)
    }

    @Test func aRefusedPermissionSaysWhereToTurnItOn() {
        let (store, audio, _, _) = make([AudioApp(bundleID: Self.dia, processes: [2], isPlaying: true)])
        audio.permission = .denied
        store.setLevel(0.3, for: Self.dia)
        #expect(store.note == AppVolumesStore.deniedNote)
        #expect(audio.gains.isEmpty)
    }

    @Test func anOutputThatRecordsIsRefusedAndTheLevelGoesBack() {
        let (store, audio, _, _) = make([AudioApp(bundleID: Self.dia, processes: [2], isPlaying: true)])
        audio.result = .outputHasInput
        store.setLevel(0.3, for: Self.dia)
        #expect(store.rows.first?.level == 1)
        #expect(store.note?.contains("record") == true)
    }

    @Test func spotifyUsesItsOwnVolumeAndNoTap() async throws {
        let (store, audio, controls, _) = make([AudioApp(bundleID: Self.spotify, processes: [5], isPlaying: true)])
        for _ in 0..<50 where store.rows.first?.level == 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.rows.first?.level == 0.7)  // read from Spotify
        store.setLevel(0.3, for: Self.spotify)
        for _ in 0..<50 where await controls.sent.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.sent == [30])
        #expect(audio.gains.isEmpty)
        store.toggleMute(Self.spotify)
        for _ in 0..<50 where await controls.sent.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.sent.last == 0)
        store.toggleMute(Self.spotify)
        for _ in 0..<50 where await controls.sent.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await controls.sent.last == 30)
    }

    @Test func muteKeepsTheLevelForLater() {
        let (store, audio, _, _) = make([AudioApp(bundleID: Self.iina, processes: [1], isPlaying: true)])
        store.setLevel(0.6, for: Self.iina)
        store.toggleMute(Self.iina)
        #expect(audio.gains.last?.1 == 0)
        #expect(store.rows.first?.muted == true)
        store.toggleMute(Self.iina)
        #expect(audio.gains.last?.1 == Float(0.6 * 0.6))
    }

    // MARK: - One level with ⌃ + volume (your report, 2026-12-11)

    @Test func controlVolumeMovesSpotifysBarAtOnceAndTheBarFeedsTheKeys() async throws {
        let (store, _, controls, _) = make([AudioApp(bundleID: Self.spotify, processes: [5], isPlaying: true)])
        for _ in 0..<200 where store.rows.first?.level != 0.7 { try await Task.sleep(for: .milliseconds(5)) }
        var told: [(Double, ScriptablePlayer)] = []
        store.onPlayerLevelSet = { told.append(($0, $1)) }
        store.playerLevelChanged(0.55, for: .spotify)   // ⌃ + volume down twice
        #expect(store.rows.first?.level == 0.55)
        #expect(told.isEmpty)                           // no echo back to the keys
        #expect(await controls.sent.isEmpty)            // the keys already told Spotify; the page doesn't again
        store.setLevel(0.3, for: Self.spotify)
        #expect(told.last?.0 == 0.3)
        #expect(told.last?.1 == .spotify)
    }

    @Test func aReadFromBeforeTheKeysCantPutTheOldLevelBack() async throws {
        let (store, _, controls, _) = make([AudioApp(bundleID: Self.spotify, processes: [5], isPlaying: true)])
        for _ in 0..<200 where store.rows.first?.level != 0.7 { try await Task.sleep(for: .milliseconds(5)) }
        store.refresh(rereadPlayers: true)               // asks Spotify (it still says 70)…
        store.playerLevelChanged(0.4, for: .spotify)     // …while ⌃ + volume sets 40
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.rows.first?.level == 0.4)
        _ = controls
    }

    @Test func openingThePageAsksSpotifyAgain() async throws {
        let (store, _, controls, _) = make([AudioApp(bundleID: Self.spotify, processes: [5], isPlaying: true)])
        for _ in 0..<200 where store.rows.first?.level != 0.7 { try await Task.sleep(for: .milliseconds(5)) }
        _ = await controls.setAppVolume(25, in: .spotify)  // you changed it in Spotify itself
        store.refresh()                                    // an ordinary refresh trusts what it has
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.rows.first?.level == 0.7)
        store.refresh(rereadPlayers: true)                 // the page opening asks again
        for _ in 0..<200 where store.rows.first?.level != 0.25 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.rows.first?.level == 0.25)
    }
}

/// The Sound page as it draws, for a visual check (`BRIM_SNAPSHOTS=<folder>`). Real apps on this Mac give the icons.
@MainActor
struct SoundPageSnapshot {
    nonisolated private static let folder = ProcessInfo.processInfo.environment["BRIM_SNAPSHOTS"]

    @Test(.enabled(if: folder != nil))
    func renderSoundPage() async throws {
        let out = URL(fileURLWithPath: try #require(Self.folder))
        let defaults = UserDefaults(suiteName: "SoundPageSnapshot.\(UUID().uuidString)")!
        let audio = FakeAppAudio()
        audio.list = [AudioApp(bundleID: "com.spotify.client", processes: [1], isPlaying: true),
                      AudioApp(bundleID: "company.thebrowser.dia", processes: [2], isPlaying: true),
                      AudioApp(bundleID: "com.colliderli.iina", processes: [3], isPlaying: false)]
        let apps = AppVolumesStore(service: audio, players: SpotifyVolume(), defaults: defaults, own: "x")
        apps.start()
        apps.setLevel(0.4, for: "company.thebrowser.dia")
        apps.setLevel(0.7, for: "com.colliderli.iina")
        audio.list[2] = AudioApp(bundleID: "com.colliderli.iina", processes: [3], isPlaying: false)
        apps.refresh()
        try await Task.sleep(for: .milliseconds(100))
        let outputs = AudioOutputsStore(service: FakeOutputs())
        outputs.start()
        for (name, asking) in [("sound-page.png", false), ("sound-page-ask.png", true)] {
            if asking {
                audio.permission = .notAsked
                apps.setLevel(0.2, for: "com.spotify.client")
                apps.setLevel(0.2, for: "company.thebrowser.dia")
            }
            let view = SoundPage(outputs: outputs, apps: apps, onDone: {})
                .padding(16)
                .frame(width: 448, height: 212)
                .background(Color.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32))
                .padding(20)
                .background(Color(white: 0.13))
                .environment(\.colorScheme, .dark)
                .environment(\.offscreenRender, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let tiff = try #require(renderer.nsImage?.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: tiff))
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent(name))
        }
        // Nothing playing: the Sound button under "Nothing playing" (1.0 list, 2026-12-14).
        let idle = MusicEmptyView()
            .environment(outputs)
            .frame(width: 448, height: 212)
            .background(Color.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32))
            .padding(20)
            .background(Color(white: 0.13))
            .environment(\.colorScheme, .dark)
            .environment(\.offscreenRender, true)
        let renderer = ImageRenderer(content: idle)
        renderer.scale = 2
        let tiff = try #require(renderer.nsImage?.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try png.write(to: out.appendingPathComponent("music-empty-sound.png"))
    }
}
