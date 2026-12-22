import AppKit
import BrimCore
import ImageIO
import os
import SQLite3

/// YouTube's own still for a video playing in Dia (`YouTubeCovers`). Asks Dia for its tabs (macOS asks you once
/// whether Brim may), then i.ytimg.com. Only while Dia is already open; nothing is sent but the video's ID.
/// YouTube's mini-player leaves no video in any tab (the tab is youtube.com/), so then Brim looks in Dia's own
/// history for the video's page by its title (your OK, 2026-12-13): only YouTube video pages are read, nothing is
/// kept or logged but whether one matched.
public struct DiaVideoCovers: VideoCoverService {
    public static let dia = "company.thebrowser.dia"

    public init() {}

    public func cover(title: String, app: String) async -> Data? {
        guard app == Self.dia,
              !NSRunningApplication.runningApplications(withBundleIdentifier: Self.dia).isEmpty else { return nil }
        // History first: a quick read Brim can repeat every 5 s. Dia's tabs (AppleScript, on the main thread) at most
        // every 25 s per video: the page you're on names the video before Dia writes it to history.
        let pages = Self.historyVideoPages()
        if let id = YouTubeCovers.videoID(playing: title, tabs: pages) {
            Self.log.notice("Dia's history: matched among \(pages.count, privacy: .public) video pages")
            return await Self.picture(for: id)
        }
        guard await MainActor.run(body: { Self.mayAskTabs(for: title) }) else { return nil }
        Self.log.notice("Dia's history: no match among \(pages.count, privacy: .public) video pages")
        let answer = await MainActor.run { Self.tabs() }
        let tabs = answer.tabs, problem = answer.problem
        if let problem { Self.log.notice("Dia's tabs: \(problem, privacy: .public)") }
        guard let id = YouTubeCovers.videoID(playing: title, tabs: tabs) else {
            let videos = tabs.filter { YouTubeCovers.videoID(from: $0.url) != nil }
            let youTube = tabs.filter { $0.url.contains("youtube") || $0.url.contains("youtu.be") }
            let words = Set(title.lowercased().split(separator: " "))
            let overlap = videos.map { tab in
                let tabWords = Set(YouTubeCovers.videoTitle(fromTab: tab.title).lowercased().split(separator: " "))
                return words.isEmpty ? 0 : Int(100 * Double(words.intersection(tabWords).count) / Double(words.count))
            }
            let shapes = youTube.filter { YouTubeCovers.videoID(from: $0.url) == nil }.map { tab -> String in
                let parts = URLComponents(string: tab.url)
                let first = parts?.path.split(separator: "/").first.map(String.init) ?? ""
                let keys = parts?.queryItems?.map(\.name).joined(separator: ",") ?? ""
                return "\(parts?.host ?? "?")/\(first.hasPrefix("@") ? "@…" : first)?\(keys) titleWords:\(Int(100 * Double(words.intersection(Set(YouTubeCovers.videoTitle(fromTab: tab.title).lowercased().split(separator: " "))).count) / Double(max(words.count, 1))))"
            }
            Self.log.notice("Other YouTube tabs: \(shapes, privacy: .public)")
            Self.log.notice("No YouTube tab matched among \(tabs.count, privacy: .public) tabs: \(youTube.count, privacy: .public) on YouTube, \(videos.count, privacy: .public) videos, word overlap \(overlap, privacy: .public)")
            return nil
        }
        return await Self.picture(for: id)
    }

    /// When Dia's tabs were last read for each title.
    @MainActor private static var tabsAsked: [String: Date] = [:]

    @MainActor static func mayAskTabs(for title: String, now: Date = Date()) -> Bool {
        if let last = tabsAsked[title], now.timeIntervalSince(last) < 25 { return false }
        if tabsAsked.count >= 20 { tabsAsked.removeAll() }
        tabsAsked[title] = now
        return true
    }

    /// YouTube's 1280 × 720 still for a video ID, from i.ytimg.com.
    static func picture(for id: String) async -> Data? {
        for url in YouTubeCovers.pictureURLs(for: id) {
            var request = URLRequest(url: url, timeoutInterval: 6)
            request.httpShouldHandleCookies = false
            guard let (data, response) = try? await URLSession.shared.data(for: request) else {
                Self.log.notice("i.ytimg.com didn't answer")
                continue
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let pixels = Self.pixels(of: data), pixels.width >= 640 else {  // 120 × 90 = none
                Self.log.notice("i.ytimg.com \(url.lastPathComponent, privacy: .public): \(status, privacy: .public)")
                continue
            }
            return data
        }
        return nil
    }

    static let log = Logger(subsystem: "com.theojones.Brim", category: "nowplaying")

    /// YouTube video pages from every Dia profile's history, newest first (Dia keeps Chrome's History file).
    static func historyVideoPages() -> [(url: String, title: String)] {
        let data = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Dia/User Data")
        let profiles = (try? FileManager.default.contentsOfDirectory(atPath: data.path)) ?? []
        return profiles.filter { $0 == "Default" || $0.hasPrefix("Profile ") }.sorted().flatMap { profile in
            videoPages(inHistory: data.appendingPathComponent(profile).appendingPathComponent("History").path)
        }
    }

    /// The newest `limit` YouTube video pages in one Chrome-style History file. Opened read-only and `immutable`:
    /// Dia keeps the file locked while it runs, and Brim never writes to it.
    static func videoPages(inHistory path: String, limit: Int = 300) -> [(url: String, title: String)] {
        guard FileManager.default.fileExists(atPath: path),
              let escaped = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [] }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2("file:\(escaped)?mode=ro&immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else { return [] }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = """
        SELECT url, title FROM urls WHERE url LIKE 'https://www.youtube.com/watch?%' OR url LIKE 'https://youtube.com/watch?%'
        ORDER BY last_visit_time DESC LIMIT ?
        """
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var pages: [(url: String, title: String)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let url = sqlite3_column_text(statement, 0), let title = sqlite3_column_text(statement, 1) else { continue }
            pages.append((String(cString: url), String(cString: title)))
        }
        return pages
    }

    /// Every tab's URL and title; one tab Dia can't answer for (a blank one) is skipped, not the lot.
    @MainActor private static func tabs() -> (tabs: [(url: String, title: String)], problem: String?) {
        let source = """
        set sep to character id 9
        set out to ""
        tell application id "\(dia)"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set out to out & (URL of t) & sep & (title of t) & linefeed
                    end try
                end repeat
            end repeat
        end tell
        return out
        """
        var error: NSDictionary?
        guard let text = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue else {
            return (tabs: [], problem: "error \(error?[NSAppleScript.errorNumber] ?? "?")")   // -1743: not allowed in Privacy settings
        }
        let tabs = text.split(separator: "\n").compactMap { line -> (url: String, title: String)? in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }
        return (tabs: tabs, problem: nil)
    }

    static func pixels(of data: Data) -> CGSize? {
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = props[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }
}
