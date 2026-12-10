import Foundation

// The Focus card (2026-11-23): after a Focus session of a minute or more, the
// island's Timers tab asks what you got done, your energy 1–5 and, if you like, what you learned. Save keeps it in
// Brim's own Focus history (Today's details). Nothing leaves your Mac. Settings → Timers, off by default.

/// What you typed in the Focus card.
public struct SessionAnswers: Equatable, Sendable {
    public var output: String
    public var energy: Int?
    public var learned: String

    public init(output: String = "", energy: Int? = nil, learned: String = "") {
        self.output = output
        self.energy = energy
        self.learned = learned
    }

    /// Save needs what you got done and your energy; Learned is optional.
    public var isComplete: Bool {
        !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...5).contains(energy ?? 0)
    }
}

/// A Focus session waiting for its card: ended, not saved or discarded yet. Kept on disk, so quitting or a crash
/// doesn't lose it: the card comes back at the next launch.
public struct PendingSession: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var session: FocusSession

    public init(id: UUID = UUID(), session: FocusSession) {
        self.id = id
        self.session = session
    }

    /// You stopped the timer: the card takes the keyboard at once. On Time's up it waits for your click (you may be
    /// typing in another app).
    public var stoppedByYou: Bool { !session.finished }
}

/// One entry of `logs/sessions.md` before it's written out: everything its lines say.
