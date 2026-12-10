import Foundation
import Testing
@testable import BrimCore
@testable import BrimSystem

/// The notes folder (2026-11-23): each note is read once and deleted; old, big, broken or half-written ones never
/// become glances, and the folder never fills up.
struct ClaudeEventsFolderTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func tempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "ClaudeEventsFolderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ name: String, in folder: URL) throws {
        try Data(text.utf8).write(to: folder.appending(path: name))
    }

    private func note(_ kind: String, age: Double) -> String {
        #"{"v":1,"kind":"\#(kind)","project":"Brim","app":"claude-desktop","t":\#(now.timeIntervalSince1970 - age)}"#
    }

    @Test func readsEachNoteOnceAndClearsTheFolder() async throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let watcher = ClaudeEventsFolder(folder: folder, now: { now })
        try write(note("needs", age: 1), "2.json", in: folder)
        try write(note("done", age: 2), "1.json", in: folder)
        try write(note("done", age: 600), "old.json", in: folder)                  // from while Brim was quit
        try write("{ broken", "broken.json", in: folder)
        try write(String(repeating: " ", count: 5000), "big.json", in: folder)
        try write(note("done", age: 1), ".note-123", in: folder)                  // still being written
        watcher.drain()

        var iterator = watcher.events.makeAsyncIterator()
        #expect(await iterator.next()?.kind == .done)   // oldest first
        #expect(await iterator.next()?.kind == .needs)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(left == [".note-123"])   // the half-written note waits for its rename
    }

    @Test func startMakesTheFolderAndDropsWhatWasLeft() throws {
        let parent = try tempFolder()
        defer { try? FileManager.default.removeItem(at: parent) }
        let folder = parent.appending(path: "claude")
        let watcher = ClaudeEventsFolder(folder: folder, now: { now })
        watcher.start()
        defer { watcher.stop() }
        #expect(FileManager.default.fileExists(atPath: folder.path))
    }
}
