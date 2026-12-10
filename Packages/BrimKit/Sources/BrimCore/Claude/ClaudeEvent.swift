import Foundation

/// "Claude needs you" (your pick, 2026-11-23): a Claude Code session finished a reply, or waits for your OK.
/// Claude Code's hooks run `scripts/claude-hook.sh`, which drops a tiny note (this) in a folder Brim watches.
/// The note holds what happened, the project folder's name, the time and which Claude app: never what Claude wrote.
public struct ClaudeEvent: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        /// The reply is finished (Claude Code's Stop hook).
        case done
        /// Claude waits for your OK on a tool (its permission prompt).
        case needs
    }

    public var kind: Kind
    /// The project folder's name, cleaned for one line ("Brim"). "Claude Code" when the note had none.
    public var project: String
    public var app: ClaudeApp
    public var date: Date

    public init(kind: Kind, project: String, app: ClaudeApp, date: Date) {
        self.kind = kind
        self.project = project
        self.app = app
        self.date = date
    }

    /// The glance's words: one plain line (Brim copy style).
    public var title: String { kind == .done ? "Claude is done" : "Claude needs you" }

    /// A note bigger than this isn't one of ours: it's deleted unread.
    public static let maxBytes = 4096
    /// Older notes are old news (Brim was asleep or quit): dropped.
    public static let maxAge: TimeInterval = 120
    /// The longest project name shown; the glance truncates further if it must.
    public static let maxProjectLength = 40

    /// Reads one note. Nil for anything that isn't a fresh, well-formed note of version 1.
    public static func parse(_ data: Data, now: Date) -> ClaudeEvent? {
        guard data.count <= maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["v"] as? NSNumber)?.intValue == 1,
              let kind = (object["kind"] as? String).flatMap(Kind.init(rawValue:)),
              let seconds = (object["t"] as? NSNumber)?.doubleValue else { return nil }
        let date = Date(timeIntervalSince1970: seconds)
        let age = now.timeIntervalSince(date)
        // A clock a few seconds apart is fine; a note from the future or from long ago is not.
        guard age <= maxAge, age >= -10 else { return nil }
        return ClaudeEvent(kind: kind, project: cleanProject(object["project"] as? String),
                           app: ClaudeApp(entrypoint: object["app"] as? String), date: date)
    }

    /// One line, no control characters, at most `maxProjectLength` characters.
    static func cleanProject(_ raw: String?) -> String {
        let scalars = (raw ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let line = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return "Claude Code" }
        return line.count > maxProjectLength ? String(line.prefix(maxProjectLength - 1)) + "…" : line
    }
}

/// Which Claude the note came from, by Claude Code's `CLAUDE_CODE_ENTRYPOINT` ("claude-desktop" in the Claude app's
/// Code tab, seen on your Mac 2026-11-23). Anything else is a terminal or an editor.
public enum ClaudeApp: Equatable, Sendable {
    case desktop
    case terminal

    public init(entrypoint: String?) {
        self = entrypoint == "claude-desktop" ? .desktop : .terminal
    }
}

/// When the glance shows. Pure, so it's unit-tested.
public enum ClaudeGlanceRules {
    /// The Claude app (its Code tab).
    public static let claudeApp = "com.anthropic.claudefordesktop"
    /// Where Claude Code runs in a terminal or an editor.
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty", "org.alacritty", "com.microsoft.VSCode", "com.todesktop.230313mt0td", "dev.zed.Zed",
    ]

    /// You're already looking at the Claude it came from: no glance.
    public static func shows(_ event: ClaudeEvent, frontApp: String?) -> Bool {
        guard let frontApp else { return true }
        switch event.app {
        case .desktop: return frontApp != claudeApp
        case .terminal: return !terminals.contains(frontApp) && !frontApp.hasPrefix("com.jetbrains.")
        }
    }
}

/// The folder of notes. A protocol, so the store's tests feed events directly.
public protocol ClaudeEventsService: AnyObject {
    var events: AsyncStream<ClaudeEvent> { get }
    func start()
    func stop()
}
