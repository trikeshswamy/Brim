import Foundation

/// What's playing, so the full-screen player shows its picture the right way (your ask, 2026-12-12: tell YouTube
/// apart from music, podcasts and IINA). Songs and podcast episodes have square covers; a video in a browser or a
/// film in a player has a wide still.
public enum MediaKind: Equatable, Sendable {
    case music, podcast, webVideo, movie

    static let browsers: Set<String> = [
        "company.thebrowser.dia", "company.thebrowser.Browser", "com.google.Chrome", "com.apple.Safari",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "com.operasoftware.Opera",
    ]
    static let moviePlayers: Set<String> = [
        "com.colliderli.iina", "com.apple.QuickTimePlayerX", "org.videolan.vlc", "com.apple.TV", "com.firecore.infuse",
    ]
    static let podcastApps: Set<String> = ["com.apple.podcasts", "fm.overcast.overcast", "au.com.shiftyjelly.podcasts"]

    /// A browser playing something with a wide picture is a video (YouTube); with a square one it's music
    /// (YouTube Music, SoundCloud). A film player is always a movie, even with no picture.
    public static func of(app: String?, pixels: CGSize?) -> MediaKind {
        guard let app else { return .music }
        if moviePlayers.contains(app) { return .movie }
        if podcastApps.contains(app) { return .podcast }
        if browsers.contains(app), CoverFit.isWide(pixels) { return .webVideo }
        return .music
    }

    public var isVideo: Bool { self == .webVideo || self == .movie }
}

/// How big the full-screen player shows a cover. Songs: the square, as before. Videos: wide, reaching past both ends
/// of the title and time row (your pick, 2026-12-12: about 680 pt on a 568 pt column; 400 and 568 were small).
public enum CoverFit {
    /// Under this many pixels on the long side, a cover is small.
    public static let small: CGFloat = 300
    /// A video is this much wider than the column: 568 → 850 pt (your pick, 2026-12-13); smaller screens scale with it.
    /// 16:9 at 850 is 478 tall: centred in the song's 568 box, 45 pt above and below, so the controls stay put.
    public static let videoReach: CGFloat = 1.5
    /// …but never wider than this.
    public static let videoWidth: CGFloat = 850
    /// A small square cover isn't stretched past this.
    public static let smallSquareSide: CGFloat = 260
    /// Wider than this is a video still (16:9 is 1.78; a 4:3 picture, 1.33, stays square).
    public static let wideRatio: CGFloat = 1.5

    /// `reach`: the player alone on screen. Beside the lyrics or queue a video stays column-wide, clear of them.
    public static func frame(pixels: CGSize?, side: CGFloat, kind: MediaKind = .music, reach: Bool = true) -> CGSize {
        let isSmall = pixels.map { max($0.width, $0.height) < small } ?? false
        if kind.isVideo {
            let ratio = pixels.flatMap { $0.height > 0 ? $0.width / $0.height : nil } ?? 16.0 / 9
            let wide = ratio >= 1 ? ratio : 16.0 / 9   // a portrait still sits in a 16:9 frame
            // A small still (YouTube gives macOS 150 × 83) is soft at any size: only a sharper picture fixes that.
            let width = reach ? min(videoWidth, (side * videoReach).rounded()) : side
            return CGSize(width: width, height: (width / wide).rounded())
        }
        let edge = isSmall ? min(side, smallSquareSide) : side
        return CGSize(width: edge, height: edge)
    }

    public static func isWide(_ pixels: CGSize?) -> Bool {
        guard let pixels, pixels.height > 0 else { return false }
        return pixels.width / pixels.height >= wideRatio
    }
}

/// YouTube's own picture for a video playing in Dia (Brim Dev trial, your ask 2026-12-12): Brim asks Dia for its
/// tabs, finds the one playing (by title), and fetches YouTube's 1280 × 720 still from i.ytimg.com.
public enum YouTubeCovers {
    /// A YouTube video ID: 11 letters, digits, `-` or `_`. Anything else never reaches a URL.
    public static func videoID(from url: String) -> String? {
        guard let parts = URLComponents(string: url), let host = parts.host?.lowercased() else { return nil }
        var id: String?
        if host == "youtu.be" {
            id = parts.path.split(separator: "/").first.map(String.init)
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if parts.path == "/watch" {
                id = parts.queryItems?.first(where: { $0.name == "v" })?.value
            } else {
                let segments = parts.path.split(separator: "/").map(String.init)
                if segments.count >= 2, ["shorts", "live", "embed"].contains(segments[0]) { id = segments[1] }
            }
        }
        guard let id, id.count == 11, id.allSatisfy({ $0.isLetter && $0.isASCII || $0.isNumber || $0 == "-" || $0 == "_" })
        else { return nil }
        return id
    }

    /// A tab's title as the video's: without YouTube's "(3) " unread count and " - YouTube" ending.
    public static func videoTitle(fromTab title: String) -> String {
        var bare = title
        if let count = bare.range(of: #"^\(\d+\+?\)\s+"#, options: .regularExpression) { bare.removeSubrange(count) }
        for ending in [" - YouTube Music", " - YouTube"] where bare.hasSuffix(ending) {
            bare.removeLast(ending.count)
            break
        }
        return bare.trimmingCharacters(in: .whitespaces)
    }

    /// The video ID of the tab playing `title`: a YouTube tab whose title is it (case aside), or else the only
    /// YouTube tab whose title contains it. Nil when unsure: the small cover stays.
    public static func videoID(playing title: String, tabs: [(url: String, title: String)]) -> String? {
        let wanted = title.trimmingCharacters(in: .whitespaces).lowercased()
        guard !wanted.isEmpty else { return nil }
        let videos = tabs.compactMap { tab in videoID(from: tab.url).map { (id: $0, title: videoTitle(fromTab: tab.title).lowercased()) } }
        if let exact = videos.first(where: { $0.title == wanted }) { return exact.id }
        let close = videos.filter { $0.title.contains(wanted) }
        return close.count == 1 ? close[0].id : nil
    }

    /// Largest first: `maxresdefault` (missing on some videos), then `hq720`. Both 1280 × 720, no black bars.
    public static func pictureURLs(for id: String) -> [URL] {
        ["maxresdefault", "hq720"].compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/\($0).jpg") }
    }
}

/// A sharper picture for a video Brim shows with a small one. Live: Dia + i.ytimg.com; tests: a fake.
public protocol VideoCoverService: Sendable {
    /// Image bytes for the video titled `title` playing in `app`, or nil.
    func cover(title: String, app: String) async -> Data?
}
