import Observation
import SwiftUI
import BrimCore

/// Headphones connecting (P-4, PRD F7): a 3 s notice with left, right and case battery, like the iPhone's.
@Observable
public final class HeadphonesStore {
    public private(set) var battery: HeadphonesBattery?
    /// The notice says "Disconnected" instead of levels.
    public private(set) var disconnected = false
    /// Shown under the switch in Settings → Notices when it isn't `.ready`.
    public private(set) var availability: Availability = .starting
    /// Settings → Notices → AirPods and headphones.
    @ObservationIgnored public var enabled = true
    /// Every connection and whether the notice showed: the health log keeps these.
    @ObservationIgnored public var onConnection: ((HeadphonesConnection, _ shown: Bool) -> Void)?

    /// When each device (by name) last showed a notice: the next one within half an hour stays quiet.
    @ObservationIgnored private var lastShown: [String: Date] = [:]
    /// The clock (tests move it).
    @ObservationIgnored var now: () -> Date = Date.init

    @ObservationIgnored private let service: any HeadphonesService
    @ObservationIgnored private let island: IslandCoordinator
    @ObservationIgnored private var listener: Task<Void, Never>?

    public init(service: any HeadphonesService, island: IslandCoordinator) {
        self.service = service
        self.island = island
    }

    public func start() {
        guard listener == nil else { return }
        let connections = service.connections
        listener = Task { [weak self] in
            for await connection in connections { self?.handle(connection) }
        }
        service.start()
        refreshAvailability()
    }

    /// Settings calls this as the Notices page opens: permission can change in System Settings meanwhile.
    public func refreshAvailability() {
        availability = service.availability
        if enabled, availability == .ready { service.start() }
    }

    /// Settings → Permissions → Grant Access. This is the only path that may start a first-time Bluetooth prompt.
    public func requestPermission() {
        service.requestAccess()
        refreshAvailability()
    }

    /// Internal so tests can feed connections directly.
    func handle(_ connection: HeadphonesConnection) {
        if connection.levelsLate {
            // The levels of the notice just shown: fill them in while it's up; never a second notice.
            if enabled, !disconnected, island.hasGlance(.headphones) { battery = connection.battery }
            return
        }
        // Keyed by device and by connect/disconnect (your report 2026-11-26: buds back 8 s after "Disconnected" were
        // skipped, because the disconnect notice counted as "shown just now").
        let device = (connection.battery.name ?? "") + (connection.disconnected ? "|off" : "|on")
        let date = now()
        let recent = !HeadphonesNoticeRules.shows(after: lastShown[device], at: date)
        let show = enabled && !connection.wasConnectedAtStart && !recent
        if show {
            lastShown[device] = date
            battery = connection.battery
            disconnected = connection.disconnected
            island.post(.headphones(at: date, disconnected: connection.disconnected))
        } else if recent, enabled {
            let minutes = Int(date.timeIntervalSince(lastShown[device] ?? date) / 60)
            Log.devices.notice("Notice skipped: the same headphones showed one \(minutes, privacy: .public) min ago")
        }
        onConnection?(connection, show)
    }
}

/// The notice's look, fed plain values: the island shows it from `HeadphonesStore`, the welcome with an example.
/// Earbuds v2 (your design 2026-11-25, mockup OK 2026-11-26): the device's own symbol (earbuds, headphones,
/// AirPods), "Connected" in grey over the name, and one ring: the lower bud's level (the one that runs out first),
/// or the headphones' one level. No ring when they report none. Yellow under 20%, red at 10% and under.
struct HeadphonesNoticeContent: View {
    let battery: HeadphonesBattery
    let disconnected: Bool

    var body: some View {
        TwoLineNotice(symbol: battery.symbolName,
                      caption: disconnected ? "Disconnected" : "Connected",
                      detail: battery.name.map(HeadphonesNoticeView.shortName) ?? "Headphones",
                      ring: disconnected ? nil : Self.ringLevel(battery).map { NoticeRing(level: $0, tint: NoticeRing.earbudsTint(for: $0)) })
            // Levels that come after the notice (0.14.1) fade in; only the ring animates.
            .animation(.easeInOut(duration: 0.2), value: battery.hasLevels)
            .accessibilityLabel(Self.spoken(battery, disconnected: disconnected))
    }

    /// The lower of the two buds (the one that runs out first), else the one level a headset reports. The case is
    /// left out: it's not what's in your ears.
    static func ringLevel(_ battery: HeadphonesBattery) -> Int? {
        let buds = [battery.left, battery.right].compactMap { $0 }
        return buds.min() ?? battery.single
    }

    /// VoiceOver keeps every part ("AirPods Pro, connected, left 80%, right 70%, case 60%").
    static func spoken(_ battery: HeadphonesBattery, disconnected: Bool) -> String {
        let name = battery.name.map(HeadphonesNoticeView.shortName) ?? "Headphones"
        guard !disconnected else { return "\(name), disconnected" }
        let parts = HeadphonesNoticeView.parts(of: battery).compactMap { part in
            part.level.map { "\(part.label == "L" ? "left" : part.label == "R" ? "right" : part.label.lowercased()) \($0)%" }
        }
        return ([name, "connected"] + parts).joined(separator: ", ")
    }
}

/// The notice: the headphones' own symbol and name, then each part's level (your pick A: letters),
/// "Connected" when they report none, or "Disconnected".
struct HeadphonesNoticeView: View {
    let store: HeadphonesStore

    var body: some View {
        if let battery = store.battery {
            HeadphonesNoticeContent(battery: battery, disconnected: store.disconnected)
        }
    }

    /// "Sam’s AirPods Pro" → "AirPods Pro": the owner's name doesn't fit a 280 pt notice.
    static func shortName(_ name: String) -> String {
        if let range = name.range(of: "’s ") ?? name.range(of: "'s ") { return String(name[range.upperBound...]) }
        return name
    }

    /// Earbuds always show L, R and Case, with "—" for a part that isn't reporting (PRD F7), e.g. a case
    /// that's closed and away. One-piece headphones show their one level.
    static func parts(of battery: HeadphonesBattery) -> [(label: String, level: Int?)] {
        if let single = battery.single, battery.left == nil, battery.right == nil { return [("", single)] }
        return [("L", battery.left), ("R", battery.right), ("Case", battery.caseLevel)]
    }
}
