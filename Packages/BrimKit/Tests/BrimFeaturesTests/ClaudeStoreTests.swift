import Foundation
import Testing
@testable import BrimCore
@testable import BrimFeatures

final class FakeClaudeEvents: ClaudeEventsService {
    let events: AsyncStream<ClaudeEvent>
    private(set) var started = 0
    private(set) var stopped = 0
    init() { (events, _) = AsyncStream.makeStream(of: ClaudeEvent.self) }
    func start() { started += 1 }
    func stop() { stopped += 1 }
}

/// "Claude needs you" (2026-11-23): off by default; on, a glance only while you're in another app.
struct ClaudeStoreTests {
    private func event(_ kind: ClaudeEvent.Kind, _ app: ClaudeApp = .desktop) -> ClaudeEvent {
        ClaudeEvent(kind: kind, project: "Brim", app: app, date: .now)
    }

    @Test func offByDefaultAndWatchesNothing() {
        let service = FakeClaudeEvents()
        let island = IslandCoordinator()
        let store = ClaudeStore(service: service, island: island, frontApp: { "com.spotify.client" })
        store.handle(event(.done))
        #expect(island.surface == .hidden)
        #expect(service.started == 0)
        store.enabled = true
        #expect(service.started == 1)
        store.enabled = false
        #expect(service.stopped == 1)
    }

    @Test func showsWhileYoureElsewhere() {
        let island = IslandCoordinator()
        let store = ClaudeStore(service: FakeClaudeEvents(), island: island, frontApp: { "com.spotify.client" })
        store.enabled = true
        var logged: [Bool] = []
        store.onEvent = { _, shown in logged.append(shown) }
        store.handle(event(.needs))
        #expect(island.surface == .compact(.claude))
        #expect(store.event?.title == "Claude needs you")
        #expect(logged == [true])
    }

    @Test func noGlanceInTheClaudeItCameFrom() {
        let island = IslandCoordinator()
        let store = ClaudeStore(service: FakeClaudeEvents(), island: island, frontApp: { "com.anthropic.claudefordesktop" })
        store.enabled = true
        store.handle(event(.done))
        #expect(island.surface == .hidden)
        #expect(store.event == nil)
    }

    @Test func theSwitchStartsOffAndIsFindable() throws {
        let suite = "ClaudeStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(IslandSettings(defaults: defaults).claudeNotices == false)
        IslandSettings(defaults: defaults).claudeNotices = true
        #expect(IslandSettings(defaults: defaults).claudeNotices)
        #expect(SettingsSearch.results(for: "claude").map(\.title) == ["Claude Code"])
    }
}
