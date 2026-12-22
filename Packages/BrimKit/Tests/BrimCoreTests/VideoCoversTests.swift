import Foundation
import Testing
@testable import BrimCore

struct VideoCoversTests {
    private let dia = "company.thebrowser.dia"
    private let small = CGSize(width: 150, height: 83), sharp = CGSize(width: 1280, height: 720)

    @Test func eachKindIsToldApart() {
        #expect(MediaKind.of(app: dia, pixels: small) == .webVideo)                          // YouTube in Dia
        #expect(MediaKind.of(app: dia, pixels: CGSize(width: 544, height: 544)) == .music)   // YouTube Music in Dia
        #expect(MediaKind.of(app: "com.spotify.client", pixels: CGSize(width: 640, height: 640)) == .music)
        #expect(MediaKind.of(app: "com.spotify.client", pixels: sharp) == .music)             // a wide Spotify canvas isn't a video
        #expect(MediaKind.of(app: "com.apple.podcasts", pixels: CGSize(width: 600, height: 600)) == .podcast)
        #expect(MediaKind.of(app: "com.colliderli.iina", pixels: nil) == .movie)              // a film with no picture
        #expect(MediaKind.of(app: nil, pixels: nil) == .music)
    }

    @Test func videosAreWideAndReachPastTheColumn() {
        #expect(CoverFit.frame(pixels: sharp, side: 568, kind: .webVideo) == CGSize(width: 850, height: 478))
        #expect(CoverFit.frame(pixels: small, side: 568, kind: .webVideo) == CGSize(width: 850, height: 470))
        #expect(CoverFit.frame(pixels: nil, side: 568, kind: .movie) == CGSize(width: 850, height: 478))
        #expect(CoverFit.frame(pixels: sharp, side: 400, kind: .webVideo) == CGSize(width: 600, height: 338))   // a smaller screen
        #expect(CoverFit.frame(pixels: sharp, side: 568, kind: .webVideo, reach: false) == CGSize(width: 568, height: 320))   // beside the lyrics   // film frame
    }

    @Test func songAndPodcastCoversStaySquare() {
        #expect(CoverFit.frame(pixels: CGSize(width: 640, height: 640), side: 568) == CGSize(width: 568, height: 568))
        #expect(CoverFit.frame(pixels: nil, side: 568) == CGSize(width: 568, height: 568))
        #expect(CoverFit.frame(pixels: CGSize(width: 120, height: 120), side: 568, kind: .podcast) == CGSize(width: 260, height: 260))
        #expect(!CoverFit.isWide(CGSize(width: 640, height: 480)))
    }

    @Test func videoIDsComeOnlyFromYouTubeAndOnlyWellFormed() {
        #expect(YouTubeCovers.videoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=30") == "dQw4w9WgXcQ")
        #expect(YouTubeCovers.videoID(from: "https://youtu.be/dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        #expect(YouTubeCovers.videoID(from: "https://m.youtube.com/shorts/abcdefghijk") == "abcdefghijk")
        #expect(YouTubeCovers.videoID(from: "https://music.youtube.com/watch?v=abc_def-123") == "abc_def-123")
        #expect(YouTubeCovers.videoID(from: "https://evil.com/watch?v=dQw4w9WgXcQ") == nil)
        #expect(YouTubeCovers.videoID(from: "https://www.youtube.com/watch?v=short") == nil)
        #expect(YouTubeCovers.videoID(from: "https://www.youtube.com/watch?v=../../x/yyyy") == nil)
    }

    @Test func theTabPlayingIsFoundByItsTitle() {
        let tabs = [
            (url: "https://www.youtube.com/watch?v=aaaaaaaaaaa", title: "(3) Another video - YouTube"),
            (url: "https://www.youtube.com/watch?v=bbbbbbbbbbb", title: "(12) Episode 412 - Sample Show - YouTube"),
            (url: "https://example.com", title: "Episode 412 - Sample Show"),
        ]
        #expect(YouTubeCovers.videoID(playing: "Episode 412 - Sample Show", tabs: tabs) == "bbbbbbbbbbb")
        #expect(YouTubeCovers.videoID(playing: "Episode 412", tabs: tabs) == "bbbbbbbbbbb")   // the only close one
        #expect(YouTubeCovers.videoID(playing: "Nothing like it", tabs: tabs) == nil)
        let twins = tabs + [(url: "https://www.youtube.com/watch?v=ccccccccccc", title: "Episode 412 part 2 - YouTube")]
        #expect(YouTubeCovers.videoID(playing: "Episode 412", tabs: twins) == nil)           // unsure: keep the small one
    }
}
