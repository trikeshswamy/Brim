import AppKit
import Observation
import BrimCore

/// Every app playing sound, each at its own level (your ask, 2026-12-10: Dia, YouTube Music, Spotify, Music, Claude,
/// IINA…). Shown on the Sound page (the output button in the Music tab).
///
/// Spotify and Music turn down through their own volume, as ⌃ + a volume key does. Every other app goes through
/// `AppAudioService` (a CoreAudio tap) only while it's under 100% or muted. Your levels for those apps are kept, so Dia
/// at 40% is still 40% tomorrow; at 100% Brim forgets it and steps out of the way.
@Observable
public final class AppVolumesStore {
    public struct Row: Identifiable, Equatable {
        public var id: String { bundleID }
        public let bundleID: String
        public let name: String
        /// 0…1, the bar's position.
        public var level: Double
        public var muted: Bool
        public var playing: Bool
    }

    public private(set) var rows: [Row] = []
    /// The app waiting for your Allow: the first time an app other than Spotify or Music goes under 100%.
    public private(set) var asking: String?
    /// One line when something didn't work; cleared by the next change that does.
    public private(set) var note: String?

    @ObservationIgnored private let service: any AppAudioService
    @ObservationIgnored private let players: any PlayerControlsService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let own: String
    /// The apps open now (bundle IDs). Empty in tests and the site's recordings; Brim passes `openApps`.
    @ObservationIgnored private let running: @MainActor () -> Set<String>
    @ObservationIgnored private var launchObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var apps: [String: AudioApp] = [:]
    /// Which apps make sound now, after every change macOS reports: how the island knows a video it can't reach
    /// still plays (your recording, 2026-12-12).
    @ObservationIgnored public var onAudibleChange: ((Set<String>) -> Void)?
    @ObservationIgnored private var levels: [String: Double]
    @ObservationIgnored private var muted: Set<String>
    /// Spotify's and Music's own volume, read from the app; and where it was before you muted it.
    @ObservationIgnored private var playerLevels: [String: Double] = [:]
    @ObservationIgnored private var beforeMute: [String: Int] = [:]
    @ObservationIgnored private var reading: Set<String> = []
    /// A drag sends many levels: only the latest waits, one Apple Event at a time per app.
    @ObservationIgnored private var waiting: [String: Int] = [:]
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private var icons: [String: NSImage] = [:]
    /// Counts outside changes to a player's level, so a read that started before one can't put the old level back.
    @ObservationIgnored private var outsideChanges: [String: Int] = [:]
    /// Every Spotify or Music level set here (the bar, mute): ⌃ + volume steps from it next (2026-12-11).
    @ObservationIgnored public var onPlayerLevelSet: ((Double, ScriptablePlayer) -> Void)?

    static let levelsKey = "appVolume.levels"
    static let mutedKey = "appVolume.muted"

    public init(service: any AppAudioService, players: any PlayerControlsService, defaults: UserDefaults = .standard,
                own: String = Bundle.main.bundleIdentifier ?? "", running: @escaping @MainActor () -> Set<String> = { [] }) {
        self.running = running
        self.service = service
        self.players = players
        self.defaults = defaults
        self.own = own
        levels = defaults.dictionary(forKey: Self.levelsKey) as? [String: Double] ?? [:]
        muted = Set(defaults.stringArray(forKey: Self.mutedKey) ?? [])
    }

    /// Every app open now, by bundle ID.
    public static func openApps() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    public func start() {
        service.onChange = { [weak self] in self?.refresh() }
        // A media app opening or quitting while quiet changes nothing CoreAudio reports.
        if launchObservers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                launchObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                })
            }
        }
        service.start()
        refresh()
    }

    /// ⌃ + volume or the full-screen slider set this player's volume: its bar moves to match, at once.
    public func playerLevelChanged(_ level: Double, for player: ScriptablePlayer) {
        let id = player.rawValue
        let level = min(max(level, 0), 1)
        outsideChanges[id, default: 0] += 1
        playerLevels[id] = level
        beforeMute[id] = nil
        update(id) { $0.level = level; $0.muted = false }
    }

    /// Reads the apps again and keeps each one you turned down at your level (a new helper, a new output).
    /// `rereadPlayers`: also ask Spotify and Music again (the page opening: you may have changed it in the app).
    public func refresh(rereadPlayers: Bool = false) {
        let list = service.apps()
        onAudibleChange?(Set(list.filter(\.isPlaying).map(\.bundleID)))
        apps = Dictionary(list.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = Set(levels.keys).union(muted)
        rows = AppVolumeRules.shown(list, changed: changed, running: running(), name: name(of:), own: own)
            .map(row(for:))
        if service.access() == .allowed {
            for app in list where !AppVolumeRules.hasOwnVolume(app.bundleID) && changed.contains(app.bundleID) {
                apply(app.bundleID, quietly: true)
            }
        }
        for row in rows where AppVolumeRules.hasOwnVolume(row.bundleID) && (rereadPlayers || playerLevels[row.bundleID] == nil) {
            readPlayer(row.bundleID)
        }
    }

    /// The bar moved (a drag or a click on it).
    public func setLevel(_ level: Double, for id: String) {
        let level = min(max(level, 0), 1)
        if let player = ScriptablePlayer(bundleID: id) {
            playerLevels[id] = level
            beforeMute[id] = nil
            update(id) { $0.level = level; $0.muted = false }
            send(Int((level * 100).rounded()), to: player)
            onPlayerLevelSet?(level, player)
            return
        }
        guard mayChange(id, to: level, muted: false) else { return }
        levels[id] = AppVolumeRules.untouched(level: level, muted: false) ? nil : level
        muted.remove(id)
        save()
        update(id) { $0.level = level; $0.muted = false }
        apply(id)
    }

    /// The app's icon: mute, or back to where it was.
    public func toggleMute(_ id: String) {
        guard let row = rows.first(where: { $0.bundleID == id }) else { return }
        if let player = ScriptablePlayer(bundleID: id) {
            if row.muted {
                let back = beforeMute.removeValue(forKey: id) ?? Int((row.level * 100).rounded())
                update(id) { $0.muted = false }
                send(back, to: player)
                onPlayerLevelSet?(Double(back) / 100, player)
            } else {
                beforeMute[id] = Int((row.level * 100).rounded())
                update(id) { $0.muted = true }
                send(0, to: player)
                onPlayerLevelSet?(0, player)
            }
            Usage.note("appVolume.mute")
            return
        }
        let mute = !row.muted
        guard mayChange(id, to: row.level, muted: mute) else { return }
        if mute { muted.insert(id) } else { muted.remove(id) }
        save()
        update(id) { $0.muted = mute }
        apply(id)
        Usage.note("appVolume.mute")
    }

    /// Your Allow on the line Brim shows: macOS then asks its own question.
    public func allow() {
        guard asking != nil else { return }
        Task { [weak self, service] in
            let granted = await service.requestAccess()
            guard let self else { return }
            self.asking = nil
            self.note = granted ? nil : Self.deniedNote
            self.refresh()
        }
    }

    public func dismissAsk() { asking = nil }

    public func icon(of id: String) -> NSImage? {
        if let icon = icons[id] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[id] = icon
        return icon
    }

    // MARK: - Inside

    static let deniedNote = "Turn on Brim in System Settings → Privacy & Security → Screen & System Audio Recording."

    /// Going under 100% (or muting) an app other than Spotify or Music needs the permission: first ask, nothing changes.
    private func mayChange(_ id: String, to level: Double, muted: Bool) -> Bool {
        guard !AppVolumeRules.untouched(level: level, muted: muted) else { return true }
        switch service.access() {
        case .allowed: return true
        case .notAsked:
            asking = id
            return false
        case .denied:
            note = Self.deniedNote
            return false
        }
    }

    private func apply(_ id: String, quietly: Bool = false) {
        guard let app = apps[id] else { return }
        let level = levels[id] ?? 1
        let gain = AppVolumeRules.untouched(level: level, muted: muted.contains(id))
            ? 1 : AppVolumeRules.gain(level: level, muted: muted.contains(id))
        switch service.setGain(gain, for: app) {
        case .done:
            if !quietly { note = nil }
        case .outputHasInput:
            note = "This output can also record, so Brim won't turn one app down on it."
            forget(id)
        case .failed:
            note = "Brim couldn't change \(name(of: id))'s volume."
            forget(id)
        }
    }

    /// Back to 100%, as if Brim had never touched it.
    private func forget(_ id: String) {
        levels[id] = nil
        muted.remove(id)
        save()
        update(id) { $0.level = 1; $0.muted = false }
    }

    private func row(for app: AudioApp) -> Row {
        let id = app.bundleID
        if AppVolumeRules.hasOwnVolume(id) {
            return Row(bundleID: id, name: name(of: id), level: playerLevels[id] ?? 1, muted: beforeMute[id] != nil,
                       playing: app.isPlaying)
        }
        return Row(bundleID: id, name: name(of: id), level: levels[id] ?? 1, muted: muted.contains(id),
                   playing: app.isPlaying)
    }

    private func update(_ id: String, _ change: (inout Row) -> Void) {
        guard let index = rows.firstIndex(where: { $0.bundleID == id }) else { return }
        change(&rows[index])
    }

    private func readPlayer(_ id: String) {
        guard let player = ScriptablePlayer(bundleID: id), !reading.contains(id) else { return }
        reading.insert(id)
        let changesBefore = outsideChanges[id, default: 0]
        Task { [weak self, players] in
            let answer = await players.appVolume(in: player)
            guard let self else { return }
            self.reading.remove(id)
            guard let answer, !self.sending.contains(id), self.outsideChanges[id, default: 0] == changesBefore else { return }
            self.playerLevels[id] = Double(answer) / 100
            self.update(id) { $0.level = Double(answer) / 100 }
        }
    }

    private func send(_ level: Int, to player: ScriptablePlayer) {
        let id = player.rawValue
        waiting[id] = level
        guard !sending.contains(id) else { return }
        sending.insert(id)
        Task { [weak self, players] in
            while let next = self?.waiting.removeValue(forKey: id) {
                _ = await players.setAppVolume(next, in: player)
            }
            self?.sending.remove(id)
        }
    }

    private func save() {
        defaults.set(levels, forKey: Self.levelsKey)
        defaults.set(Array(muted).sorted(), forKey: Self.mutedKey)
    }

    private func name(of id: String) -> String {
        if let name = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName { return name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id.split(separator: ".").last.map(String.init) ?? id
    }
}
