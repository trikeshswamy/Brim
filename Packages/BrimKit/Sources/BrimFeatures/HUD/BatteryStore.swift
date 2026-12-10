import Observation
import SwiftUI
import BrimCore

/// The Mac's battery for the island (P-4, PRD F10): a 3 s notice when you plug in (charging or not),
/// when it's full, and when Low Power Mode turns on or off. Quiet at launch; event-driven.
@Observable
public final class BatteryStore {
    public private(set) var state: BatteryState?
    public private(set) var notice: BatteryNotice?
    /// Counts notices, so the icon's bounce plays again for each one.
    public private(set) var noticeCount = 0
    /// Settings → Notices → Battery.
    @ObservationIgnored public var enabled = true

    @ObservationIgnored private let service: any BatteryService
    @ObservationIgnored private let island: IslandCoordinator
    @ObservationIgnored private var listener: Task<Void, Never>?

    public init(service: any BatteryService, island: IslandCoordinator) {
        self.service = service
        self.island = island
    }

    public func start() {
        guard listener == nil else { return }
        let states = service.states
        listener = Task { [weak self] in
            for await state in states { self?.handle(state) }
        }
        service.start()
    }

    /// Internal so tests can feed readings directly.
    func handle(_ next: BatteryState) {
        let previous = state
        state = next
        guard enabled, let notice = BatteryNotice.notice(from: previous, to: next) else { return }
        if case .pluggedIn = notice {
            if let words = PlugInRules.notice(for: next) { show(words) }  // at once: "Charging" or "Plugged In"
        } else {
            show(notice)
        }
    }

    #if DEBUG
    /// Debug (`--preview-battery`): a notice with a made-up reading, to see how it looks.
    public func debugShow(_ notice: BatteryNotice, state: BatteryState) {
        self.state = state
        show(notice)
    }
    #endif

    private func show(_ notice: BatteryNotice) {
        self.notice = notice
        noticeCount += 1
        island.post(.battery(at: .now))
    }
}

/// Charging v2 (your mockup OK, 2026-11-26): the 48 pt two-line notice. What happened in grey ("Charging"), the
/// detail in white ("Full by 3:40 PM"), the level in a ring: green while charging or full, yellow in Low Power Mode,
/// yellow under 20% and red at 10% otherwise.
struct BatteryNoticeView: View {
    let store: BatteryStore

    var body: some View {
        let notice = store.notice
        TwoLineNotice(symbol: Self.leadingSymbol(notice) ?? store.state?.symbolName ?? "battery.100percent",
                      symbolTint: tint,
                      caption: Self.caption(notice),
                      detail: Self.detail(notice, state: store.state),
                      ring: store.state.map { NoticeRing(level: $0.percent, tint: ringTint($0.percent)) })
            .symbolEffect(.bounce, value: store.noticeCount)  // plays once per notice, then idles
            .accessibilityLabel(notice?.title ?? "Battery")
    }

    static func caption(_ notice: BatteryNotice?) -> String {
        switch notice {
        case .pluggedIn(true)?: "Charging"
        case .pluggedIn(false)?: "Plugged in"
        case .fullyCharged?: "Fully charged"
        case .lowPowerMode?: "Low Power Mode"
        case .lowBattery(let critical)?: critical ? "Battery very low" : "Low battery"
        case nil: "Battery"
        }
    }

    /// "Full by 3:40 PM" once macOS has an estimate (it's still working it out in the first minute: then "On power").
    static func detail(_ notice: BatteryNotice?, state: BatteryState?, now: Date = .now) -> String {
        switch notice {
        case .pluggedIn?:
            if let minutes = state?.minutesToFull { return "Full by " + Clock.time(now.addingTimeInterval(Double(minutes) * 60)) }
            return "On power"
        case .fullyCharged?: return "You can unplug"
        case .lowPowerMode(let on)?: return on ? "On" : "Off"
        case .lowBattery(let critical)?:
            if let minutes = state?.minutesToEmpty { return "About " + Self.duration(minutes) + " left" }
            return critical ? "Plug in now" : "Plug in soon"
        case nil: return state.map { "\($0.percent)%" } ?? ""
        }
    }

    /// "45 min", "1 h 20 min".
    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    private var tint: Color {
        switch store.notice {
        case .pluggedIn(true)?, .fullyCharged?: .green
        case .lowPowerMode(true)?, .lowBattery(false)?: .yellow
        case .lowBattery(true)?: .red
        default: .primary
        }
    }

    private func ringTint(_ level: Int) -> Color {
        switch store.notice {
        case .pluggedIn(true)?, .fullyCharged?: .green
        case .lowPowerMode(true)?, .lowBattery(false)?: .yellow
        case .lowBattery(true)?: .red
        default: NoticeRing.tint(for: level)
        }
    }

    static func leadingSymbol(_ notice: BatteryNotice?) -> String? {
        switch notice {
        case .pluggedIn(true)?: "bolt.fill"
        case .pluggedIn(false)?: "powerplug.fill"
        case .fullyCharged?: "checkmark.circle.fill"
        case .lowPowerMode?, .lowBattery?, nil: nil  // the battery's own symbol, tinted
        }
    }
}
