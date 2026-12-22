import Foundation
import SQLite3
import Testing
import BrimCore
@testable import BrimSystem

/// The mini-player's sharp cover (2026-12-13): the video's page is found in a Chrome-style History file.
struct DiaHistoryTests {
    private func makeHistory(_ rows: [(String, String, Int)]) -> String {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("History-\(UUID().uuidString)").path
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        sqlite3_exec(db, "CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, last_visit_time INTEGER)", nil, nil, nil)
        for (url, title, time) in rows {
            sqlite3_exec(db, "INSERT INTO urls (url, title, last_visit_time) VALUES ('\(url)', '\(title)', \(time))", nil, nil, nil)
        }
        sqlite3_close(db)
        return path
    }

    @Test func onlyVideoPagesNewestFirst() {
        let path = makeHistory([
            ("https://www.youtube.com/watch?v=aaaaaaaaaaa", "Older - YouTube", 1),
            ("https://mail.example.com/inbox", "Inbox", 5),
            ("https://www.youtube.com/", "YouTube", 6),
            ("https://www.youtube.com/watch?v=bbbbbbbbbbb&t=30", "Newer - YouTube", 9),
        ])
        let pages = DiaVideoCovers.videoPages(inHistory: path)
        #expect(pages.map(\.title) == ["Newer - YouTube", "Older - YouTube"])
    }

    @Test func theMiniPlayersVideoIsFoundByItsTitle() {
        let path = makeHistory([
            ("https://www.youtube.com/watch?v=mVD4DCDh-hU", "Why Ambitious Men Struggle To Find Love - Riley Green (live performance) - YouTube", 3),
            ("https://www.youtube.com/watch?v=tKhH4ce8lKs", "Something Else - YouTube", 4),
        ])
        let pages = DiaVideoCovers.videoPages(inHistory: path)
        #expect(YouTubeCovers.videoID(playing: "Why Ambitious Men Struggle To Find Love - Riley Green (live performance)", tabs: pages)
                == "mVD4DCDh-hU")
    }

    @Test func aMissingFileGivesNothing() {
        #expect(DiaVideoCovers.videoPages(inHistory: "/nonexistent/History").isEmpty)
    }
}

/// Dia's tabs are read at most every 25 s per video, so the 5 s retries stay cheap (2026-12-13).
struct DiaTabsPacingTests {
    @Test func tabsAreAskedAtMostEvery25Seconds() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let title = "pacing-\(UUID().uuidString)"
        #expect(DiaVideoCovers.mayAskTabs(for: title, now: start))
        #expect(!DiaVideoCovers.mayAskTabs(for: title, now: start.addingTimeInterval(5)))
        #expect(!DiaVideoCovers.mayAskTabs(for: title, now: start.addingTimeInterval(20)))
        #expect(DiaVideoCovers.mayAskTabs(for: title, now: start.addingTimeInterval(26)))
    }
}
