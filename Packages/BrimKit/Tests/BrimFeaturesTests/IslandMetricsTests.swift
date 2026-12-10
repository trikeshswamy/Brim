import CoreGraphics
import Testing
@testable import BrimCore
@testable import BrimFeatures

/// Design rules written down as tests, so a later tweak can't silently break them.
struct IslandMetricsTests {
    @Test func pillsMatchYourPicks() {
        // Mockups, 2026-09-30: glass B 128 × 34, black D 185 × 32; the title peek keeps the height.
        #expect(IslandMetrics.size(for: .compact(.keptMusic), appearance: .liquidGlass) == CGSize(width: 128, height: 34))
        #expect(IslandMetrics.size(for: .compact(.keptMusic), appearance: .black) == CGSize(width: 185, height: 32))
        for look in IslandAppearance.allCases {
            let kept = IslandMetrics.size(for: .compact(.keptMusic), appearance: look)
            // Volume and brightness inside the pill, at its size (2026-09-30).
            #expect(IslandMetrics.size(for: .compact(.hud(.volume)), appearance: look) == kept)
            #expect(IslandMetrics.size(for: .compact(.hud(.brightness)), appearance: look) == kept)
            #expect(IslandMetrics.size(for: .compact(.timer), appearance: look) == kept)
        }
    }

    /// Your pick from the side-by-side (2026-10-01): 59% of the pill's height, ~7 pt clear around the cover.
    @Test func pillArtworkIsYourPick() {
        #expect(IslandMetrics.pillArtSize(appearance: .liquidGlass) == 20)
        #expect(IslandMetrics.pillArtSize(appearance: .black) == 19)
    }

    /// A click from the slim line's countdown bar rightwards opens its tab (your check, 2026-10-01).
    @Test func theSlimBarStartsRightOfTheLine() {
        let all = IslandMetrics.SlimParts(line: true, dot: true, bar: true)
        #expect(IslandMetrics.slimBarStart(appearance: .liquidGlass, parts: all) == 55)  // 154 wide, bar 22
        #expect(IslandMetrics.slimBarStart(appearance: .black, parts: all) == 51)        // 134 wide, bar 16
    }

    @Test func everyGlanceHasOneSize() {
        // docs/05-interaction-model.md: one glance size, 320 × the pill's height; events only grow sideways.
        // Every notice is one size (your pick, 2026-11-23): AirPods and charging too; 48 tall (2026-11-26, was the pill's).
        let glances: [IslandActivity.Kind] = [.nowPlaying, .calendar, .timerNotice, .timerDone, .claude, .headphones, .battery]
        for look in IslandAppearance.allCases {
            let height: CGFloat = 48
            for kind in glances {
                #expect(IslandMetrics.size(for: .compact(kind), appearance: look) == CGSize(width: 300, height: height), "\(kind)")
            }
            // Volume and brightness stay in the pill: they're a slider, not a notice.
            #expect(IslandMetrics.size(for: .compact(.hud(.volume)), appearance: look) == IslandMetrics.pillSize(appearance: look))
        }
    }

    @Test func pillStaysAboveApplesHUD() {
        // Apple's volume/brightness HUD starts about 40 pt from the top of the screen (measured from your
        // screenshots, 2026-09-29). It only appears when "Show only Brim's HUD" is off; the pill stays above it.
        for look in IslandAppearance.allCases {
            #expect(IslandMetrics.pillBottom(appearance: look) <= 40)   // touching at most, never covering
        }
    }

    @Test func hudAndPillAreCapsules() {
        // "The whole island is the slider", like your iPhone's (2026-09-29): round ends on both.
        // (Values go into typed constants first: arithmetic inside #expect can be re-typed as Double.)
        for look in IslandAppearance.allCases {
            let pillRound: CGFloat = IslandMetrics.pillSize(appearance: look).height / 2
            #expect(IslandMetrics.cornerRadius(for: .compact(.hud(.volume)), appearance: look) == pillRound)
            let glanceRound: CGFloat = IslandMetrics.glanceHeight / 2  // a notice is a capsule at its own 48 pt
            #expect(IslandMetrics.cornerRadius(for: .compact(.nowPlaying), appearance: look) == glanceRound)
            #expect(IslandMetrics.cornerRadius(for: .compact(.keptMusic), appearance: look) == pillRound)
        }
    }

    @Test func blackHangsFromTheEdgeAndGlassFloats() {
        #expect(IslandMetrics.topGap(for: .compact(.nowPlaying), appearance: .black) == 0)
        #expect(IslandMetrics.topGap(for: .expanded(.music), appearance: .black) == 0)
        #expect(IslandMetrics.topGap(for: .compact(.nowPlaying), appearance: .liquidGlass) == 6)
    }

    @Test func slimLineCoversNoToolbarControls() {
        // Toolbar buttons and fields start about 8–10 pt below the top edge. Marks never make it taller.
        let marked = IslandMetrics.SlimParts(line: true, dot: true, bar: true)
        for look in IslandAppearance.allCases {
            for parts in [IslandMetrics.SlimParts(), marked] {
                let height: CGFloat = IslandMetrics.size(for: .slim, appearance: look, slim: parts).height
                let bottom: CGFloat = IslandMetrics.topGap(for: .slim, appearance: look) + height
                #expect(bottom <= 9)
            }
        }
    }

    /// Your pick A: the line widens only by the marks it carries.
    @Test func slimMarksWidenTheLine() {
        let plainGlass: CGFloat = IslandMetrics.size(for: .slim, appearance: .liquidGlass).width
        let plainBlack: CGFloat = IslandMetrics.size(for: .slim, appearance: .black).width
        #expect(plainGlass == 120 && plainBlack == 140)                     // unchanged without marks
        let all = IslandMetrics.SlimParts(line: true, dot: true, bar: true)
        let glass: CGFloat = IslandMetrics.size(for: .slim, appearance: .liquidGlass, slim: all).width
        let black: CGFloat = IslandMetrics.size(for: .slim, appearance: .black, slim: all).width
        #expect(glass == 154)                                                // 4 + 4 + 120 + 4 + 22
        #expect(black == 170)                                                // 4 + 5 + 104 + 5 + 16, + 18 each side
        let marksOnly = IslandMetrics.SlimParts(line: false, dot: true, bar: true)
        let bare: CGFloat = IslandMetrics.size(for: .slim, appearance: .liquidGlass, slim: marksOnly).width
        #expect(bare == 30)                                                  // no music: just the marks
    }

    @Test func everyTabHasTheTabRowAndFits() {
        // One height for every tab (your pick, 2026-11-23): switching tabs never changes the island's size.
        for page in ExpandedPage.allCases {
            #expect(IslandMetrics.size(for: .expanded(page), appearance: .liquidGlass) == CGSize(width: 340, height: 196), "\(page)")
        }
        // Quick add: the same height while you type; taller only while the month grid or the wheels are open.
        #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: .liquidGlass, quickAddHeight: 110).height == 196)
        #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: .liquidGlass, quickAddHeight: 265).height == CGFloat(265 + 52 + 28))
        // The panel never resizes, so every tab plus the gap must fit inside it.
        for look in IslandAppearance.allCases {
            for page in ExpandedPage.allCases {
                let size = IslandMetrics.size(for: .expanded(page), appearance: look)
                let bottom: CGFloat = IslandMetrics.topGap(for: .expanded(page), appearance: look) + size.height
                #expect(bottom <= IslandMetrics.panelSize.height, "\(page)")
            }
        }
    }

    @Test func blackHUDAndRingFloat() {
        // Your notes, 2026-09-30: in Black the HUD lets go of the edge (a floating capsule, no shoulders, no rim),
        // and the timer ring is a floating circle clear of the edge.
        let hud = IslandSurface.compact(.hud(.volume))
        let half: CGFloat = IslandMetrics.pillSize(appearance: .black).height / 2
        #expect(IslandMetrics.topGap(for: hud, appearance: .black) == 6)
        #expect(IslandMetrics.notchShoulder(for: hud) == 0)
        #expect(IslandMetrics.notchTopRadius(for: hud, appearance: .black) == half)
        #expect(IslandMetrics.notchTopRadius(for: .compact(.keptMusic), appearance: .black) == 0)  // the music notch hangs
        let ring = IslandMetrics.timerBubble(appearance: .black)
        #expect(ring.top == 4 && ring.side == 30)
        // A floating HUD still clears Apple's HUD (about 40 pt down).
        let hudBottom: CGFloat = IslandMetrics.topGap(for: hud, appearance: .black) + IslandMetrics.size(for: hud, appearance: .black).height
        #expect(hudBottom <= 40)
    }

    @Test func notchLookGrowsOutOfTheCameraHousing() {
        // Your picks, 2026-12-10, on the MacBook Air M5 (notch 179 × 32 pt): the Notch look starts at the screen's top
        // edge. What rests sits in 36 pt wings beside the camera (the housing has no pixels); the HUD, notices and the
        // open island grow down out of the notch, their content under the camera.
        let m5 = IslandDisplayGeometry(screenSize: CGSize(width: 1470, height: 956), notchWidth: 179,
                                       topSafeInset: 32, backingScale: 2, menuBarHeight: 34)
        #expect(m5.panelTopInset(for: .black) == 0)
        #expect(m5.panelTopInset(for: .blackPill) == 32)    // floating looks keep starting under the housing
        #expect(m5.panelTopInset(for: .liquidGlass) == 32)
        // Resting shapes: the notch plus a wing each side, menu-bar tall (its bottom edge lines up with the bar's), no
        // band, 6 pt flares and 8 pt corners (your picks, 2026-12-10: 44 wings and 16 pt corners read as a blob).
        let resting = CGSize(width: 179 + 72, height: 34)
        for surface in [IslandSurface.compact(.keptMusic), .compact(.timer), .compact(.keepAwake), .compact(.resting), .slim] {
            #expect(IslandMetrics.size(for: surface, appearance: .black, geometry: m5) == resting)
            #expect(IslandMetrics.cameraBand(for: surface, appearance: .black, geometry: m5) == 0)
            #expect(IslandMetrics.notchShoulder(for: surface, appearance: .black, geometry: m5) == 6)
        }
        #expect(IslandMetrics.cornerRadius(for: .compact(.keptMusic), appearance: .black, geometry: m5) == 8)
        // With the menu bar hidden the pill is never shorter than the notch.
        let hiddenBar = IslandDisplayGeometry(screenSize: CGSize(width: 1470, height: 956), notchWidth: 179,
                                              topSafeInset: 32, backingScale: 2, menuBarHeight: 0)
        #expect(IslandMetrics.pillSize(appearance: .black, geometry: hiddenBar).height == 32)
        // Notices: the open island's width, so opening one only grows it down.
        #expect(IslandMetrics.size(for: .compact(.headphones), appearance: .black, geometry: m5) == CGSize(width: 340, height: 80))
        // Layout A: the tabs sit beside the camera; every page starts 8 pt under them, one height on every tab (188).
        #expect(IslandMetrics.tabRow(appearance: .black, geometry: m5) == 0)
        #expect(IslandMetrics.size(for: .expanded(.music), appearance: .black, geometry: m5) == CGSize(width: 340, height: 188))
        #expect(IslandMetrics.size(for: .expanded(.timers), appearance: .black, geometry: m5) == CGSize(width: 340, height: 188))
        #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: .black, geometry: m5) == CGSize(width: 340, height: 188))
        #expect(IslandMetrics.tabRow(appearance: .blackPill, geometry: m5) == 28)
        #expect(IslandMetrics.notchShoulder(for: .expanded(.music), appearance: .black, geometry: m5) == 20)
        // The HUD: macOS 27's 301 × 64 under the notch, merged with it: no gap, no round top, 14 pt flares, and its
        // lower half the same capsule as macOS's (32 pt corners). Notices stop at 22.
        let hud = IslandSurface.compact(.hud(.volume))
        #expect(IslandMetrics.size(for: hud, appearance: .black, geometry: m5) == CGSize(width: 301, height: 96))
        #expect(IslandMetrics.topGap(for: hud, appearance: .black, geometry: m5) == 0)
        #expect(IslandMetrics.notchTopRadius(for: hud, appearance: .black, geometry: m5) == 0)
        #expect(IslandMetrics.notchShoulder(for: hud, appearance: .black, geometry: m5) == 14)
        #expect(IslandMetrics.cornerRadius(for: hud, appearance: .black, geometry: m5) == 32)
        #expect(IslandMetrics.cornerRadius(for: .compact(.headphones), appearance: .black, geometry: m5) == 22)
        // The countdown bar is the right wing's.
        #expect(IslandMetrics.slimBarStart(appearance: .black, parts: .init(bar: true), geometry: m5) == 89.5)
        #expect(IslandMetrics.dayAgendaHeight(underNotch: true) == 116)  // three events and a peek: 156 − 8 − 28 − 2 − 2
        // Black Pill and Glass on the same screen: unchanged, and their HUD keeps floating without shoulders.
        #expect(IslandMetrics.size(for: .expanded(.music), appearance: .blackPill, geometry: m5) == CGSize(width: 340, height: 196))
        #expect(IslandMetrics.size(for: .compact(.keptMusic), appearance: .blackPill, geometry: m5) == CGSize(width: 128, height: 34))
        #expect(IslandMetrics.topGap(for: hud, appearance: .blackPill, geometry: m5) == 6)
        #expect(IslandMetrics.notchShoulder(for: hud, appearance: .blackPill, geometry: m5) == 0)
        // The tallest island (Quick add's month grid) plus its 20 pt flares still fits the panel.
        let tallest = IslandMetrics.size(for: .expanded(.calendar), appearance: .black, geometry: m5, quickAddHeight: 280)
        #expect(tallest.height <= IslandMetrics.panelSize.height)
        #expect(tallest.width + 40 <= IslandMetrics.panelSize.width)
    }

    @Test func notchProfileDrivesBlackGeometry() {
        let narrow = IslandDisplayGeometry(screenSize: CGSize(width: 900, height: 600), notchWidth: 160,
                                            topSafeInset: 32, backingScale: 2)
        let wide = IslandDisplayGeometry(screenSize: CGSize(width: 1200, height: 800), notchWidth: 210,
                                         topSafeInset: 32, backingScale: 2)

        // The resting pill follows the notch: its width plus a 36 pt wing each side (2026-12-10).
        #expect(IslandMetrics.pillSize(appearance: .black, geometry: narrow).width == 232)  // 160 + 2 × 36
        #expect(IslandMetrics.pillSize(appearance: .black, geometry: wide).width == 282)  // 210 + 2 × 36
        #expect(IslandMetrics.size(for: .compact(.keptMusic), appearance: .black, geometry: wide).width == 282)
        #expect(IslandMetrics.notchShoulder(for: .compact(.keptMusic), geometry: wide) == 6)
    }

    @Test func expandedContentRespectsSmallDisplayProfile() {
        let small = IslandDisplayGeometry(screenSize: CGSize(width: 370, height: 600), notchWidth: nil,
                                           topSafeInset: 0, backingScale: 2)
        let normal = IslandDisplayGeometry(screenSize: CGSize(width: 1440, height: 900), notchWidth: 185,
                                            topSafeInset: 32, backingScale: 2)

        #expect(IslandMetrics.size(for: .expanded(.music), appearance: .liquidGlass, geometry: small).width == 322)  // 370 − 48
        #expect(IslandMetrics.size(for: .expanded(.music), appearance: .liquidGlass, geometry: normal).width == 340)
    }

    @Test func onlyNotchedDisplaysReserveTheTopSafeArea() {
        let notch = IslandDisplayGeometry(screenSize: CGSize(width: 1200, height: 800), notchWidth: 185,
                                          topSafeInset: 32, backingScale: 2)
        let noNotch = IslandDisplayGeometry(screenSize: CGSize(width: 1440, height: 900), notchWidth: nil,
                                            topSafeInset: 0, backingScale: 2)

        #expect(notch.islandTopInset == 32)
        #expect(noNotch.islandTopInset == 0)
    }
}
