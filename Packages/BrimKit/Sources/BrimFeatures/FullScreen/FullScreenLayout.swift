import CoreGraphics

/// Where and how big the full-screen player draws on this screen: Apple Music's layout, measured.
///
/// Apple Music splits the screen in two halves (your screenshots, 2026-11-14 on a 1920 × 1080 TV and 2026-11-16 on
/// the 1440 × 900 Mac): the cover, title and controls sit centred in the left half (at a quarter of the width), and
/// the lyrics start just right of the middle (51% of the width) and run to about 94%. Their sizes follow the width:
/// lyrics ≈ 2.6% of it (38 pt on the Mac, 50 on the TV), the controls column 28% (403 and 538 pt). The cover stays
/// about 400 pt (403 on the Mac, 392 on the TV).
///
/// Before 2026-11-16 Brim centred one block (cover, gap, lyrics) in the middle with 34 pt lyrics, so on the Mac it
/// looked small and in the middle next to Apple's (your report).
/// Since 2026-12-10 (your pick, the 27 Nov mockup redrawn for the M5): gutters instead of halves. One gutter, 8% of
/// the height, around everything and between the two sides; the cover is as big as the height allows (the title,
/// progress and controls need `belowCover` under it) and the lyrics take the rest of the width. On the M5 (1470 × 956):
/// gutter 76, cover 568 (was 404), lyrics from 720, 674 wide, 47 pt (was 38).
struct FullScreenLayout: Equatable {
    /// What the sizes follow: the width, but no more than a 16:9 screen of this height, so a very wide, short screen
    /// doesn't get lyrics too tall for it (that wider screen centres the 16:9 area).
    let unit: CGFloat
    /// 8% of the height: around the edges and between the cover's side and the lyrics.
    let gutter: CGFloat
    let artSize: CGFloat
    /// The left side: cover, title, progress and controls, as wide as the cover.
    let columnWidth: CGFloat
    /// The middle of the left side, from the left edge, while the lyrics or queue show (alone, it's centred).
    let columnCenterX: CGFloat
    /// The right side's left edge (lyrics or queue), from the screen's left edge.
    let sideX: CGFloat
    let lyricsWidth: CGFloat
    /// The right side's height: the screen less a gutter above and below.
    let sideHeight: CGFloat
    let lyricsSize: CGFloat
    /// Between one lyric line and the next.
    let lyricsSpacing: CGFloat
    /// Between the buttons in the controls row, so they spread across a wider column like Apple's.
    let controlSpacing: CGFloat

    /// Under the cover: 22 gap, title and artist, progress, the controls row and its dots (measured in the render).
    static let belowCover: CGFloat = 188
    /// The cover's share of the width left after the three gutters (the mockup's 560 : 664 on 1440 × 900).
    static let coverShare: CGFloat = 0.4575

    init(size: CGSize) {
        let unit = min(size.width, size.height * 16 / 9)
        self.unit = unit
        let left = ((size.width - unit) / 2).rounded()
        gutter = (size.height * 0.08).rounded()
        let inner = unit - 3 * gutter
        artSize = max(200, min(size.height - 2 * gutter - Self.belowCover, inner * Self.coverShare).rounded())
        columnWidth = artSize
        columnCenterX = left + gutter + artSize / 2
        sideX = left + 2 * gutter + artSize
        lyricsWidth = inner - artSize
        sideHeight = size.height - 2 * gutter
        lyricsSize = (unit * 0.0319 * 2).rounded() / 2
        lyricsSpacing = (lyricsSize * 1.24).rounded()
        controlSpacing = Self.controlSpacing(for: columnWidth)
    }

    /// Between the buttons for a row this wide: 40 at 403 pt, 77 at 568, 139 at a video's 850 (your OK on the mockup,
    /// 2026-12-13: the video's buttons span ~45% of its row instead of a small cluster under it).
    static func controlSpacing(for width: CGFloat) -> CGFloat {
        40 + max(0, width - 403) * 30 / 135
    }

    /// For the lyrics' other texts ("Finding lyrics…", plain lyrics, "No lyrics for this song yet."): they grow with them.
    var textScale: CGFloat { lyricsSize / 34 }
}
