import CoreGraphics
import BrimCore

/// Every island size in one place (PRD §7.1). Points, measured on a 1440 × 900 pt screen.
public enum IslandMetrics {
    /// The panel never changes size: the largest island (460 × 200) plus the gap.
    /// SwiftUI animates the island's shape inside it, because resizing a window mid-animation stutters.
    /// 360 tall since Quick add's month grid (v3, 2026-11-23): the tallest island is the Calendar tab with the grid open.
    /// The window is see-through and lets clicks through outside the island, so the extra room covers nothing.
    /// 400 tall since the Notch look grew out of the camera housing (2026-12-10): that tallest island plus a notch's
    /// camera band (32 pt on the M5 Air, 38 on a 16" Pro) still fits.
    public static let panelSize = CGSize(width: 460, height: 400)
    /// The invisible strip at the very top that notices the pointer.
    public static let hoverStrip = CGSize(width: 240, height: 2)
    /// The kept pill, artwork and waveform only (your picks from mockups, 2026-09-30): Liquid Glass 128 × 34
    /// (small but substantial), Black 185 × 32 (exactly a 14" MacBook Pro notch).
    public static func pillSize(appearance: IslandAppearance,
                                geometry: IslandDisplayGeometry = .reference) -> CGSize {
        switch appearance {
        case .liquidGlass, .blackPill: CGSize(width: 128, height: 34)
        case .black:
            // On a notched display the pill is the notch plus a wing each side (your pick, 2026-12-10): the camera
            // housing has no pixels, so the cover and bars live in the wings.
            if let wings = wings(appearance: appearance, geometry: geometry) {
                // As tall as the menu bar (34 on the M5), so its bottom edge lines up with the bar's (your pick,
                // 2026-12-10); never shorter than the notch while the menu bar is hidden.
                CGSize(width: wings.notch + 2 * wings.wing, height: max(geometry.topSafeInset, geometry.menuBarHeight))
            } else {
                CGSize(width: geometry.blackPillWidth, height: 32)
            }
        }
    }

    /// The Notch look on a notched display: 36 pt of black each side of the camera housing (your pick, 2026-12-10,
    /// MacBook Air M5: notch 179, so the resting pill is 251; 44 looked too big). Everything that rests shows only here.
    public static let wingWidth: CGFloat = 36
    /// The notch's width and the wing width, or nil where there are no wings (Glass, Black Pill, no notch).
    public static func wings(appearance: IslandAppearance,
                             geometry: IslandDisplayGeometry) -> (notch: CGFloat, wing: CGFloat)? {
        guard notchBand(appearance: appearance, geometry: geometry) > 0, let notch = geometry.notchWidth else { return nil }
        return (notch, wingWidth)
    }
    /// The notched Notch look's HUD: macOS 27's own HUD measured from your screenshot (2026-12-10), 301 × 64, under the
    /// notch, with its lower half the same capsule (32 pt corners).
    public static let notchHUDSize = CGSize(width: 301, height: 64)
    /// The kept pill's artwork: 59% of its height, 20 pt in Glass and 19 in Black (your pick from a side-by-side,
    /// 2026-10-01; it was 24 / 22, which nearly touched the capsule). ~7 pt clear on every side, like the waveform.
    public static func pillArtSize(appearance: IslandAppearance,
                                   geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        (pillSize(appearance: appearance, geometry: geometry).height * 0.59).rounded()
    }
    /// Every glance (song change, battery, AirPods, calendar, timer notices, Time's up) has one size: 300 × 48.
    /// 48 (your pick, 2026-11-26; was the pill's 34): a touch taller, so two short lines fit, still slimmer than Droppy's
    /// ~64. The pill grows 14 pt down for the notice's few seconds, then goes back.
    /// 300 (your ask, 2026-11-26: "a touch shorter"; was 320): the longest name ("OnePlus Nord Buds 3r") and its
    /// ring still fit with room, and song titles lose ~3 letters. Under ~290 the event notice's title + Join gets tight.
    public static let glanceWidth: CGFloat = 300
    public static let glanceHeight: CGFloat = 48
    public static func glanceSize(appearance: IslandAppearance,
                                  geometry: IslandDisplayGeometry = .reference) -> CGSize {
        CGSize(width: glanceWidth, height: max(glanceHeight, pillSize(appearance: appearance, geometry: geometry).height))
    }
    /// The open island's tab row (icons at the top, your pick 2026-09-30), always there when it's open.
    public static let tabBarHeight: CGFloat = 28
    /// The tab row's height inside the page: none under a notch, where the tabs sit 2 | 2 beside the camera.
    public static func tabRow(appearance: IslandAppearance, geometry: IslandDisplayGeometry) -> CGFloat {
        notchBand(appearance: appearance, geometry: geometry) > 0 ? 0 : tabBarHeight
    }
    /// One height for every tab under the tab row (your pick, 2026-11-23: the island no longer changes height when
    /// you switch tabs). 168 + the tab row = 196 (240 was "big as shit" next to Droppy, 210 "a touch" big; 160 can't
    /// fit Music's 166): Music, Timers with one running timer, the Calendar's 3 events with the 4th peeking, the
    /// Focus card with Learned open, and Quick add while you type all fit. More rows scroll.
    public static let tabContentHeight: CGFloat = 168
    /// The Calendar tab's agenda: what's left under the time row (8 + 26 + 8 above, 10 below).
    public static let agendaHeight: CGFloat = tabContentHeight - 8 - 26 - 8 - 10
    /// Calendar v2 (layout B): the agenda under the clock and ‹ day › row (28 + 6 above, 10 below). 3 events and a
    /// 16 pt peek of the 4th.
    public static let dayAgendaHeight: CGFloat = tabContentHeight - 28 - 6 - 10
    /// Under a notch every page starts 8 pt under the camera row and the island is 12 pt shorter (340 × 188), the same
    /// on every tab (your pick, 2026-12-10: the gap under the tabs changed from page to page).
    public static let notchPageHeight: CGFloat = 156
    public static let notchPageTop: CGFloat = 8
    /// Layout A under a notch: the clock and the date on one line (2026-12-10; was 40 with the date over the clock).
    public static let notchCalendarHeader: CGFloat = 28
    /// The day list under a notch: the page less its top, the header, a 2 pt gap and a 2 pt bottom: 116, three full
    /// events (3 × 32 + 2 × 4 = 104) and the top of a fourth fading out.
    public static func dayAgendaHeight(underNotch: Bool) -> CGFloat {
        underNotch ? notchPageHeight - notchPageTop - notchCalendarHeader - 2 - 2 : dayAgendaHeight
    }
    /// The open island's page height: 156 under a notch, 168 elsewhere.
    public static func pageHeight(appearance: IslandAppearance, geometry: IslandDisplayGeometry) -> CGFloat {
        notchBand(appearance: appearance, geometry: geometry) > 0 ? notchPageHeight : tabContentHeight
    }
    /// Quick add's form in the Calendar tab: the one page that may be taller, and only while the month grid or the
    /// time wheels are open (they can't fit in 168). Otherwise it's the same height as every tab.
    /// `newLayout` (Calendar v2): no header row above the form, only the 10 pt top margin.
    public static func calendarHeight(quickAddHeight: CGFloat?, newLayout: Bool = false,
                                      page: CGFloat = tabContentHeight) -> CGFloat {
        guard let quickAddHeight else { return page }
        return max(page, (newLayout ? 10 : 8 + 26 + 8) + quickAddHeight + 10)
    }
    /// "Time's up" on the pill: a click this close to its right edge is Stop; the next 60 pt are Break.
    public static let timesUpStopZone: CGFloat = 56
    public static let timesUpBreakZone: CGFloat = 60
    /// A click this close to the calendar reminder's right edge is on its Join button.
    public static let reminderJoinZone: CGFloat = 64

    /// The timer ring beside the music pill (your picks, 2026-09-30). `centreOffset` is from the pill's centre,
    /// `top` from the screen's top edge.
    /// - Glass: 1.1 × the pill's height, 8 pt away, centred on the pill.
    /// - Black: a floating 30 pt circle, 4 pt below the edge, 12 pt from the notch. It never hangs from the edge.
    public static func timerBubble(appearance: IslandAppearance,
                                   geometry: IslandDisplayGeometry = .reference) -> (side: CGFloat, centreOffset: CGFloat, top: CGFloat) {
        let pill = pillSize(appearance: appearance, geometry: geometry)
        switch appearance {
        case .liquidGlass, .blackPill:
            let side = (pill.height * 1.1).rounded()
            return (side, pill.width / 2 + 8 + side / 2,
                    topGap(for: .compact(.keptMusic), appearance: appearance, geometry: geometry) - (side - pill.height) / 2)
        case .black:
            let side: CGFloat = 30
            return (side, pill.width / 2 + notchShoulder(for: .compact(.keptMusic), appearance: appearance, geometry: geometry)
                    + 12 + side / 2, 4)
        }
    }
    /// Black notch: the small inward curves where it meets the top edge. They sit outside the island's width.
    /// None on a detached shape (the Black HUD floats).
    /// On a notched display in the Notch look they grow with the shape (your asks, 2026-12-10): 6 pt at rest (10 read as a
    /// blob), 14 for the HUD and notices, 20 for the open island.
    public static func notchShoulder(for surface: IslandSurface, appearance: IslandAppearance = .black,
                                     geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        if notchBand(appearance: appearance, geometry: geometry) > 0 {
            switch surface {
            case .expanded: return 20
            case .hidden, .slim, .compact(.keptMusic), .compact(.timer), .compact(.keepAwake), .compact(.resting): return 6
            case .compact: return 14
            }
        }
        if surface.isHUD { return 0 }
        guard geometry.isNotched else { return surface == .slim ? 4 : 6 }
        let referenceWidth: CGFloat = 185
        let ratio = geometry.blackPillWidth / referenceWidth
        return (surface == .slim ? 4 : 6) * ratio
    }
    /// Black: the volume/brightness HUD lets go of the edge and floats as a capsule (your pick, 2026-09-30);
    /// everything else hangs with a flat top.
    public static func notchTopRadius(for surface: IslandSurface, appearance: IslandAppearance,
                                      geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        surface.isHUD && notchBand(appearance: appearance, geometry: geometry) == 0
            ? baseSize(for: surface, appearance: appearance, geometry: geometry).height / 2 : 0
    }

    /// The Notch look on a notched display (your pick, 2026-12-10, MacBook Air M5): every shape grows out of the
    /// camera housing, so its top `notchBand` points are the notch itself and its content sits under the camera.
    /// 0 everywhere else: Liquid Glass, Black Pill, and screens without a notch keep their shapes.
    public static func notchBand(appearance: IslandAppearance, geometry: IslandDisplayGeometry) -> CGFloat {
        appearance == .black && hasCameraBand(geometry) ? geometry.topSafeInset : 0
    }

    /// How much of `surface`'s height is that band. What rests (music, timer, keep-awake, Brim asleep, the slim line)
    /// lives in the wings beside the camera, notch-tall, so it gets none: nothing hangs below the menu bar.
    public static func cameraBand(for surface: IslandSurface, appearance: IslandAppearance,
                                  geometry: IslandDisplayGeometry) -> CGFloat {
        isWinged(surface) ? 0 : notchBand(appearance: appearance, geometry: geometry)
    }

    /// The surfaces that rest in the wings on a notched display.
    public static func isWinged(_ surface: IslandSurface) -> Bool {
        switch surface {
        case .hidden, .slim, .compact(.keptMusic), .compact(.timer), .compact(.keepAwake), .compact(.resting): true
        default: false
        }
    }

    private static func hasCameraBand(_ geometry: IslandDisplayGeometry) -> Bool { geometry.hasCameraHousing }

    /// Distance from the top edge of the screen.
    /// Glass floats below the edge (the slim line closer to it); Black hangs from the edge like a notch, except
    /// the HUD, which floats like Glass (your pick, 2026-09-30).
    /// On a notched display the Black HUD grows out of the notch instead (your pick, 2026-12-10).
    public static func topGap(for surface: IslandSurface, appearance: IslandAppearance,
                              geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        switch appearance {
        case .black: surface.isHUD && notchBand(appearance: appearance, geometry: geometry) == 0 ? 6 : 0
        case .liquidGlass, .blackPill: surface == .slim ? 3 : 6
        }
    }

    /// The slim line's parts (your pick A, 2026-09-30): the line itself (music), a dot for keep-awake on its left, and a
    /// draining bar for the next countdown on its right.
    public struct SlimParts: Equatable, Sendable {
        public var line: Bool
        public var dot: Bool
        public var bar: Bool

        public init(line: Bool = true, dot: Bool = false, bar: Bool = false) {
            self.line = line
            self.dot = dot
            self.bar = bar
        }
    }

    /// Glass: the line 120, the dot 4, the bar 22, 4 pt apart. Black: inside the notch the line is 104, the dot 4, the
    /// bar 16, 5 pt apart, with the notch's 18 pt margins.
    public static func slimPartWidths(appearance: IslandAppearance,
                                      geometry: IslandDisplayGeometry = .reference) -> (line: CGFloat, dot: CGFloat, bar: CGFloat, gap: CGFloat) {
        guard appearance == .black else { return (120, 4, 22, 4) }
        let scale = geometry.blackPillWidth / 185
        return (104 * scale, 4, 16 * scale, 5)
    }

    /// How far right of the slim line's middle its countdown bar starts (clicks from there open the countdown's tab).
    public static func slimBarStart(appearance: IslandAppearance, parts: SlimParts,
                                    geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        // In the wings the bar is the right wing's (the music line and keep-awake dot sit in the left one).
        if let wings = wings(appearance: appearance, geometry: geometry) { return wings.notch / 2 }
        let w = slimPartWidths(appearance: appearance, geometry: geometry)
        let pieces = [parts.dot ? w.dot : nil, parts.line ? w.line : nil, parts.bar ? w.bar : nil].compactMap { $0 }
        let inner = pieces.reduce(0, +) + w.gap * CGFloat(max(pieces.count - 1, 0))
        return inner / 2 - w.bar
    }

    static func slimSize(appearance: IslandAppearance, parts: SlimParts,
                         geometry: IslandDisplayGeometry = .reference) -> CGSize {
        let w = slimPartWidths(appearance: appearance, geometry: geometry)
        let pieces = [parts.dot ? w.dot : nil, parts.line ? w.line : nil, parts.bar ? w.bar : nil].compactMap { $0 }
        let inner = pieces.reduce(0, +) + w.gap * CGFloat(max(pieces.count - 1, 0))
        return appearance == .black ? CGSize(width: inner + 36, height: 9) : CGSize(width: inner, height: 4)
    }

    /// `slim`: what the slim line carries. `quickAddHeight`: Quick add's form, while it's open.
    /// `calendarNewLayout`: Settings → Calendar → New calendar layout.
    /// On a notched display in the Notch look, every shape but the kept pill is at least the notch's width and its
    /// camera band taller (`cameraBand`): the content keeps its own size, under the camera.
    public static func size(for surface: IslandSurface, appearance: IslandAppearance, slim: SlimParts = SlimParts(),
                            geometry: IslandDisplayGeometry = .reference, quickAddHeight: CGFloat? = nil,
                            calendarNewLayout: Bool = false) -> CGSize {
        let base = baseSize(for: surface, appearance: appearance, slim: slim, geometry: geometry,
                            quickAddHeight: quickAddHeight, calendarNewLayout: calendarNewLayout)
        let band = cameraBand(for: surface, appearance: appearance, geometry: geometry)
        guard band > 0 else { return base }
        return CGSize(width: max(base.width, geometry.notchWidth ?? 0), height: base.height + band)
    }

    /// The content's own size, without the camera band.
    static func baseSize(for surface: IslandSurface, appearance: IslandAppearance, slim: SlimParts = SlimParts(),
                         geometry: IslandDisplayGeometry = .reference, quickAddHeight: CGFloat? = nil,
                         calendarNewLayout: Bool = false) -> CGSize {
        switch surface {
        case .hidden: CGSize(width: 180, height: 26)
        // Thin enough to cover no toolbar controls, which start about 8 pt below the edge.
        case .slim where wings(appearance: appearance, geometry: geometry) != nil:
            pillSize(appearance: appearance, geometry: geometry)
        case .slim: slimSize(appearance: appearance, parts: slim, geometry: geometry)
        case .compact(.keptMusic): pillSize(appearance: appearance, geometry: geometry)
        // Volume and brightness show inside the pill, at its size: the pill never changes shape for a key press.
        // The charging notice too (your report, 2026-10-29: it was longer than the volume HUD for a percentage).
        // Volume and brightness are a slider in the pill, not a notice; a running timer is a Live Activity.
        case .compact(.hud) where wings(appearance: appearance, geometry: geometry) != nil: notchHUDSize
        case .compact(.hud), .compact(.timer): pillSize(appearance: appearance, geometry: geometry)
        // (`where` covers only the pattern it follows, so one case each.)
        case .compact(.keepAwake) where wings(appearance: appearance, geometry: geometry) != nil:
            pillSize(appearance: appearance, geometry: geometry)
        case .compact(.resting) where wings(appearance: appearance, geometry: geometry) != nil:
            pillSize(appearance: appearance, geometry: geometry)
        // Keep-awake alone, and Brim asleep: a small pill, twice as wide as it is tall.
        case .compact(.keepAwake), .compact(.resting): CGSize(width: pillSize(appearance: appearance, geometry: geometry).height * 2,
                                           height: pillSize(appearance: appearance, geometry: geometry).height)
        // Every notice is one size (your pick, 2026-11-23): AirPods (was 260) and charging (was the pill) too.
        case .compact(.nowPlaying), .compact(.calendar), .compact(.timerNotice), .compact(.timerDone), .compact(.claude),
             .compact(.headphones), .compact(.battery):
            wings(appearance: appearance, geometry: geometry) != nil
                // Under the notch, notices are the open island's width: opening one only grows it down.
                ? CGSize(width: geometry.expandedWidth, height: glanceHeight)
                : glanceSize(appearance: appearance, geometry: geometry)
        // Every tab has the tab row on top.
        // Under the notch the tab row sits beside the camera (layout A, your pick 2026-12-10), so the page has no row.
        case .expanded(.music), .expanded(.timers):
            CGSize(width: geometry.expandedWidth,
                   height: pageHeight(appearance: appearance, geometry: geometry) + tabRow(appearance: appearance, geometry: geometry))
        case .expanded(.calendar):
            CGSize(width: geometry.expandedWidth,
                   height: calendarHeight(quickAddHeight: quickAddHeight, newLayout: calendarNewLayout,
                                          page: pageHeight(appearance: appearance, geometry: geometry))
                   + tabRow(appearance: appearance, geometry: geometry))
        }
    }

    /// Compact shapes are capsules, the HUD included ("the whole island is the slider", 2026-09-29).
    /// Open: 24 pt. In Black these are the notch's bottom corners.
    public static func cornerRadius(for surface: IslandSurface, appearance: IslandAppearance,
                                    geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        switch surface {
        case .hidden, .slim, .compact:
            // Under the notch: 8 pt at rest, like the camera housing's own corners (16 read as a blob, your pick
            // 2026-12-10); the HUD rounds like macOS's capsule (32); notices stop at 22 so they don't turn into a bowl.
            notchBand(appearance: appearance, geometry: geometry) > 0
                ? (isWinged(surface) ? 8
                   : surface.isHUD ? baseSize(for: surface, appearance: appearance, geometry: geometry).height / 2
                   : min(baseSize(for: surface, appearance: appearance, geometry: geometry).height / 2, 22))
                : baseSize(for: surface, appearance: appearance, geometry: geometry).height / 2
        case .expanded: 30  // rounder (was 24), closer to Apple's island curve (your pick, 2026-11-24)
        }
    }

    /// Lowest point the pill reaches. Apple's volume/brightness HUD starts about 40 pt from the top; the pill
    /// never overlaps it when "Show only Brim's HUD" is off (tested in IslandMetricsTests). Glass B floating
    /// 6 pt down ends exactly at 40: touching, never covering (your pick, kept as you saw it).
    public static func pillBottom(appearance: IslandAppearance,
                                  geometry: IslandDisplayGeometry = .reference) -> CGFloat {
        let pill = IslandSurface.compact(.keptMusic)
        return topGap(for: pill, appearance: appearance, geometry: geometry) + size(for: pill, appearance: appearance, geometry: geometry).height
    }
}

extension IslandMetrics {
    /// How much the resting pill grows the moment the pointer arrives: 2 pt down and 2 pt each side (2026-12-11).
    public static let pointerGrow: CGFloat = 2

    /// The pill states that answer the pointer: the ones that sit there at rest. Not notices or the HUD (they come and
    /// go by themselves), not "Time's up" (it waits for your click), not the open island or the slim line.
    public static func answersPointer(_ surface: IslandSurface) -> Bool {
        switch surface {
        case .compact(.keptMusic), .compact(.timer), .compact(.keepAwake), .compact(.resting): true
        default: false
        }
    }
}
