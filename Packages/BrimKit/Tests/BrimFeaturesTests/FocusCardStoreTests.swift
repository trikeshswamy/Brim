import Foundation
import Testing
@testable import BrimCore
@testable import BrimFeatures

/// The Focus card (2026-11-23): off by default; on, each Focus session waits for it; Save hands your answers to Focus
/// history, Discard keeps nothing; what waits survives a quit.
struct FocusCardStoreTests {
    func defaults() throws -> (UserDefaults, String) {
        let suite = "FocusCardStoreTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    func session(finished: Bool = true) -> FocusSession {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return FocusSession(start: start, end: start.addingTimeInterval(25 * 60), planned: 1500, focused: 1500,
                            finished: finished, label: "Study")
    }

    @Test func offByDefaultNothingWaits() throws {
        let (d, suite) = try defaults(); defer { d.removePersistentDomain(forName: suite) }
        let card = FocusCardStore(defaults: d)
        card.ended(session())
        #expect(card.current == nil)
        #expect(IslandSettings(defaults: d).focusCard == false)
        #expect(SettingsSearch.results(for: "energy").map(\.title).contains("After Focus, ask what you got done"))
    }

    @Test func saveGoesToHistoryAndDiscardKeepsNothing() throws {
        let (d, suite) = try defaults(); defer { d.removePersistentDomain(forName: suite) }
        let card = FocusCardStore(defaults: d)
        card.enabled = true
        var saved: [SessionAnswers] = []
        card.onSaved = { _, answers in saved.append(answers) }
        card.ended(session())
        card.ended(session(finished: false))
        card.save()                                   // not complete yet: nothing
        #expect(saved.isEmpty && card.waiting.count == 2)
        card.answers = SessionAnswers(output: "Wrote the intro", energy: 4, learned: "async let")
        card.save()
        #expect(saved.map(\.output) == ["Wrote the intro"] && card.waiting.count == 1)
        #expect(card.answers == SessionAnswers())   // fresh for the next one
        card.discard()
        #expect(card.current == nil && saved.count == 1)
    }

    @Test func whatWaitsSurvivesAQuitAndTurningOffDropsIt() throws {
        let (d, suite) = try defaults(); defer { d.removePersistentDomain(forName: suite) }
        let card = FocusCardStore(defaults: d)
        card.enabled = true
        card.ended(session())
        #expect(FocusCardStore(defaults: d).waiting.count == 1)   // a relaunch
        card.enabled = false
        #expect(card.waiting.isEmpty && FocusCardStore(defaults: d).waiting.isEmpty)
    }

    @Test func theNoteCarriesLearned() {
        #expect(SessionNote(text: "Wrote the intro", energy: 4, learned: " async let ").line
                == "Wrote the intro · Energy 4 · Learned: async let")
        #expect(SessionNote(text: "Read", energy: nil, learned: "").learned == nil)
    }
}
