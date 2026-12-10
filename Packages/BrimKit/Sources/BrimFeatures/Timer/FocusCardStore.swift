import Foundation
import Observation
import BrimCore

/// The Focus card's state (2026-11-23): Focus sessions waiting for it (oldest first, kept
/// on disk), what you're typing for the first one, and whether it has the island's keyboard. Save hands your answers to
/// Brim's Focus history (`onSaved`); nothing is written anywhere else. Settings → Timers → "After Focus, ask what you
/// got done" (off by default): off, nothing waits.
@Observable
public final class FocusCardStore {
    /// Ended Focus sessions not yet saved or discarded, oldest first. The card shows the first.
    public private(set) var waiting: [PendingSession] = []
    public var answers = SessionAnswers()
    /// "+ Learned" was clicked.
    public var learnedOpen = false
    /// The card has your keyboard: you stopped the timer, or clicked Time's up or the card. The island stays open and
    /// takes your typing while this is on; Save, Discard or leaving the tab end it.
    public var hasKeyboard = false
    /// Settings → Timers. Turning it off drops what's waiting.
    public var enabled = false {
        didSet { if !enabled, !waiting.isEmpty { waiting = []; keepWaiting() } }
    }

    public var current: PendingSession? { waiting.first }
    /// Save: the session and what you wrote (the app keeps it in Focus history, shown in Today's details).
    @ObservationIgnored public var onSaved: ((FocusSession, SessionAnswers) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        waiting = defaults.data(forKey: Key.waiting).flatMap { try? JSONDecoder().decode([PendingSession].self, from: $0) } ?? []
    }

    /// A Focus session of a minute or more ended or was stopped (`TimerStore`): it waits for its card, while the switch
    /// is on. Breaks and mis-starts never get here.
    public func ended(_ session: FocusSession) {
        guard enabled else { return }
        waiting.append(PendingSession(session: session))
        keepWaiting()
    }

    public func save() {
        guard let pending = current, answers.isComplete else { return }
        onSaved?(pending.session, answers)
        Usage.note("focusCard.saved")
        advance(past: pending)
    }

    /// A mis-start: nothing is kept.
    public func discard() {
        guard let pending = current else { return }
        Usage.note("focusCard.discarded")
        advance(past: pending)
    }

    private func advance(past pending: PendingSession) {
        waiting.removeAll { $0.id == pending.id }
        answers = SessionAnswers()
        learnedOpen = false
        keepWaiting()
    }

    /// On disk at every change: a quit or a crash loses nothing.
    private func keepWaiting() {
        if waiting.isEmpty {
            defaults.removeObject(forKey: Key.waiting)
        } else {
            defaults.set(try? JSONEncoder().encode(waiting), forKey: Key.waiting)
        }
    }

    private enum Key {
        static let waiting = "focusCard.waiting"
    }
}
