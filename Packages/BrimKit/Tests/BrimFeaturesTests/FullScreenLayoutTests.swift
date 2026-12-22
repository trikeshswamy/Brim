import CoreGraphics
import Testing
@testable import BrimFeatures

/// The full-screen player is laid out like Apple Music's, measured from your screenshots of Apple Music on the
/// 1440 × 900 Mac (2026-11-16) and a 1920 × 1080 TV (2026-11-14).
struct FullScreenLayoutTests {
    /// Your M5 (1470 × 956), the 27 Nov mockup's gutters (approved 2026-12-10).
    @Test func theM5GetsGutters() {
        let m5 = FullScreenLayout(size: CGSize(width: 1470, height: 956))
        #expect(m5.gutter == 76)
        #expect(m5.artSize == 568)          // was 404
        #expect(m5.columnWidth == 568)
        #expect(m5.columnCenterX == 360)    // gutter + half the cover
        #expect(m5.sideX == 720)            // two gutters + the cover
        #expect(m5.lyricsWidth == 674)      // to a gutter from the right edge
        #expect(m5.lyricsSize == 47)        // was 38
        #expect(m5.sideHeight == 804)
        #expect(m5.sideX + m5.lyricsWidth == 1470 - m5.gutter)
    }

    @Test func the1440MacAndATV() {
        let mac = FullScreenLayout(size: CGSize(width: 1440, height: 900))
        #expect(mac.gutter == 72)
        #expect(mac.artSize == 560)         // the 27 Nov mockup: 560
        #expect(mac.sideX == 704)           // the mockup: 704
        #expect(mac.lyricsSize == 46)
        let tv = FullScreenLayout(size: CGSize(width: 1920, height: 1080))
        #expect(tv.gutter == 86)
        #expect(tv.artSize == 720)          // the height decides: 1080 − 2 × 86 − 188
        #expect(tv.lyricsSize == 61)
    }

    @Test func theTwoSidesNeverOverlap() {
        for size in [CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080),
                     CGSize(width: 2560, height: 1440), CGSize(width: 3440, height: 1440), CGSize(width: 1024, height: 768)] {
            let layout = FullScreenLayout(size: size)
            #expect(layout.columnCenterX + layout.columnWidth / 2 < layout.sideX, "\(size)")
            #expect(layout.sideX + layout.lyricsWidth < size.width, "\(size)")
            #expect(layout.artSize <= layout.columnWidth, "\(size)")
        }
    }

    @Test func aWideShortScreenSizesByItsHeight() {
        let wide = FullScreenLayout(size: CGSize(width: 3440, height: 1080))
        let tv = FullScreenLayout(size: CGSize(width: 1920, height: 1080))
        #expect(wide.lyricsSize == tv.lyricsSize)
        #expect(wide.columnWidth == tv.columnWidth)
    }

    /// A video's 850 pt row spreads its buttons ~139 pt apart; a song's 568 pt column keeps ~77 (mockup OK, 2026-12-13).
    @Test func buttonGapsFollowTheRowWidth() {
        #expect(FullScreenLayout.controlSpacing(for: 403) == 40)
        #expect(abs(FullScreenLayout.controlSpacing(for: 568) - 76.7) < 0.1)
        #expect(abs(FullScreenLayout.controlSpacing(for: 850) - 139.3) < 0.1)
        #expect(FullScreenLayout(size: CGSize(width: 1470, height: 956)).controlSpacing
                == FullScreenLayout.controlSpacing(for: 568))
    }
}
