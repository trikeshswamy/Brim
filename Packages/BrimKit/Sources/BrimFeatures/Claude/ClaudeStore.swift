import Observation
import SwiftUI
import BrimCore

/// "Claude needs you" (your pick, 2026-11-23): a glance when a Claude Code session finishes or waits for your OK,
/// while you're in another app. Settings → Notices → Claude Code, off by default.
@Observable
public final class ClaudeStore {
    /// The glance's note, while it shows.
    public private(set) var event: ClaudeEvent?
    /// Counts glances, so the symbol's bounce plays again for each one.
    public private(set) var shownCount = 0
    /// Settings → Notices → Claude Code. Off: the folder isn't watched at all.
    @ObservationIgnored public var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            enabled ? startWatching() : service.stop()
        }
    }
    /// Each note, and whether it showed: for the health log (never the project's name).
    @ObservationIgnored public var onEvent: ((ClaudeEvent, Bool) -> Void)?

    @ObservationIgnored private let service: any ClaudeEventsService
    @ObservationIgnored private let island: IslandCoordinator
    @ObservationIgnored private let frontApp: () -> String?
    @ObservationIgnored private var listener: Task<Void, Never>?

    /// `frontApp`: the bundle ID of the app in front (`NSWorkspace`'s, in the app).
    public init(service: any ClaudeEventsService, island: IslandCoordinator, frontApp: @escaping () -> String?) {
        self.service = service
        self.island = island
        self.frontApp = frontApp
    }

    private func startWatching() {
        if listener == nil {
            let events = service.events
            listener = Task { [weak self] in
                for await event in events { self?.handle(event) }
            }
        }
        service.start()
    }

    /// Internal so tests can feed notes directly.
    func handle(_ next: ClaudeEvent) {
        guard enabled else { return }
        let shows = ClaudeGlanceRules.shows(next, frontApp: frontApp())
        onEvent?(next, shows)
        guard shows else {
            Usage.note("claude.skipped.front")
            return
        }
        event = next
        shownCount += 1
        island.post(.claude(at: .now, needsYou: next.kind == .needs))
    }
}

/// The glance: what happened on the left, the project on the right, in one line (Brim copy style).
struct ClaudeNoticeView: View {
    let store: ClaudeStore

    var body: some View {
        let event = store.event
        HStack(spacing: 8) {
            Image(systemName: event?.kind == .needs ? "hand.raised.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(event?.kind == .needs ? Color.orange : Color.green)
                .symbolEffect(.bounce, value: store.shownCount)
            Text(event?.title ?? "Claude")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 6)
            if let project = event?.project {
                Text(project)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(event.map { "\($0.title), \($0.project)" } ?? "Claude")
    }
}
