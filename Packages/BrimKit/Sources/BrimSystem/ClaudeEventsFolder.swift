import Foundation
import BrimCore
import os

/// The notes Claude Code's hook drops (`scripts/claude-hook.sh`), in
/// `~/Library/Application Support/Brim Events/claude/`: a folder outside both Brims' own, so your Brim and Brim Dev
/// read the same notes (only one runs at a time). macOS tells Brim when the folder changes (a kqueue source, no
/// polling). Each note is read once, then deleted; old, oversized or broken notes are deleted unread.
public final class ClaudeEventsFolder: ClaudeEventsService {
    public let events: AsyncStream<ClaudeEvent>
    private let continuation: AsyncStream<ClaudeEvent>.Continuation
    private let folder: URL
    private let now: () -> Date
    private var source: DispatchSourceFileSystemObject?

    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Brim Events/claude", directoryHint: .isDirectory)
    }

    public init(folder: URL = ClaudeEventsFolder.defaultFolder, now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.now = now
        (events, continuation) = AsyncStream.makeStream(of: ClaudeEvent.self)
    }

    public func start() {
        guard source == nil else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            Log.app.error("Claude notes: can't watch the folder (\(errno, privacy: .public))")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write],
                                                               queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.drain() } }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
        drain()  // notes left from while Brim was quit: too old by now, so they're only cleared
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    /// Reads and deletes every note in the folder, oldest first. Internal so tests can call it.
    func drain() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var found: [ClaudeEvent] = []
        // Hidden names are notes still being written (the hook renames them when whole).
        for name in names where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let url = folder.appending(path: name)
            defer { try? FileManager.default.removeItem(at: url) }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
            guard size <= ClaudeEvent.maxBytes, let data = try? Data(contentsOf: url),
                  let event = ClaudeEvent.parse(data, now: now()) else { continue }
            found.append(event)
        }
        for event in found.sorted(by: { $0.date < $1.date }) { continuation.yield(event) }
    }
}
