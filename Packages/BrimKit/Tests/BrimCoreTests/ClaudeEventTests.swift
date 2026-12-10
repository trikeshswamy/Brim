import Foundation
import Testing
@testable import BrimCore

/// "Claude needs you" (2026-11-23): only a fresh, well-formed note becomes a glance; anything else is dropped.
struct ClaudeEventTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func note(_ fields: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: fields)
    }

    private func good(_ changes: [String: Any] = [:]) -> Data {
        var fields: [String: Any] = ["v": 1, "kind": "done", "project": "Brim", "app": "claude-desktop",
                                     "t": now.timeIntervalSince1970 - 1]
        fields.merge(changes) { $1 }
        return note(fields)
    }

    @Test func readsTheHooksNote() throws {
        let event = try #require(ClaudeEvent.parse(good(), now: now))
        #expect(event.kind == .done)
        #expect(event.project == "Brim")
        #expect(event.app == .desktop)
        #expect(event.title == "Claude is done")
        #expect(ClaudeEvent.parse(good(["kind": "needs", "app": "cli"]), now: now)?.title == "Claude needs you")
        #expect(ClaudeEvent.parse(good(["app": "cli"]), now: now)?.app == .terminal)
    }

    @Test func dropsOldFutureAndBrokenNotes() {
        #expect(ClaudeEvent.parse(good(["t": now.timeIntervalSince1970 - 121]), now: now) == nil)  // Brim was quit
        #expect(ClaudeEvent.parse(good(["t": now.timeIntervalSince1970 + 60]), now: now) == nil)
        #expect(ClaudeEvent.parse(good(["v": 2]), now: now) == nil)
        #expect(ClaudeEvent.parse(good(["kind": "rm -rf"]), now: now) == nil)
        #expect(ClaudeEvent.parse(Data("not json".utf8), now: now) == nil)
        #expect(ClaudeEvent.parse(Data(repeating: 32, count: ClaudeEvent.maxBytes + 1), now: now) == nil)
    }

    @Test func theProjectNameIsOneShortLine() {
        #expect(ClaudeEvent.parse(good(["project": ""]), now: now)?.project == "Claude Code")
        #expect(ClaudeEvent.parse(good(["project": NSNull()]), now: now)?.project == "Claude Code")
        #expect(ClaudeEvent.parse(good(["project": "Bad\nName\u{7}"]), now: now)?.project == "BadName")
        let long = String(repeating: "a", count: 90)
        let shown = ClaudeEvent.parse(good(["project": long]), now: now)?.project ?? ""
        #expect(shown.count == ClaudeEvent.maxProjectLength)
        #expect(shown.hasSuffix("…"))
    }

    @Test func noGlanceWhileYouLookAtThatClaude() {
        let desktop = ClaudeEvent(kind: .done, project: "Brim", app: .desktop, date: now)
        let terminal = ClaudeEvent(kind: .done, project: "Brim", app: .terminal, date: now)
        #expect(!ClaudeGlanceRules.shows(desktop, frontApp: "com.anthropic.claudefordesktop"))
        #expect(ClaudeGlanceRules.shows(desktop, frontApp: "com.apple.Terminal"))  // the Code tab, while you're in Terminal
        #expect(ClaudeGlanceRules.shows(desktop, frontApp: "company.thebrowser.dia"))
        #expect(!ClaudeGlanceRules.shows(terminal, frontApp: "com.apple.Terminal"))
        #expect(!ClaudeGlanceRules.shows(terminal, frontApp: "com.jetbrains.intellij"))
        #expect(ClaudeGlanceRules.shows(terminal, frontApp: "com.spotify.client"))
        #expect(ClaudeGlanceRules.shows(terminal, frontApp: nil))
    }

    @Test func waitsItsTurnAndKeepsFocusQuiet() {
        let done = IslandActivity.claude(at: now, needsYou: false)
        let needs = IslandActivity.claude(at: now, needsYou: true)
        #expect(done.waitsForTurn)
        #expect(!IslandActivity.Kind.claude.getsThroughFocus)
        #expect(done.duration == 4 && needs.duration == 8)
        #expect(needs.priority > done.priority)
        #expect(needs.priority < IslandActivity.calendar(at: now).priority)  // a class reminder still wins
        #expect(IslandActivity.Kind.claude.usageName == "claude")
    }
}
