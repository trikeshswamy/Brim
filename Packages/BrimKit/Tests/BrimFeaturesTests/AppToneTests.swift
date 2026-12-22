import AppKit
import Testing
@testable import BrimFeatures

/// The edge bar's app colour (2026-12-11).
struct AppToneTests {
    private func icon(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in color.setFill(); rect.fill(); return true }
    }

    @Test func aColouredIconGivesItsColour() throws {
        let tone = try #require(AppTone.tone(of: icon(NSColor(srgbRed: 0.12, green: 0.84, blue: 0.38, alpha: 1))))
        let green = try #require(tone.usingColorSpace(.sRGB))
        #expect(green.greenComponent > 0.7 && green.redComponent < 0.3)
    }

    @Test func aGreyIconGivesNone() {
        #expect(AppTone.tone(of: icon(NSColor(white: 0.5, alpha: 1))) == nil)
        #expect(AppTone.tone(of: icon(.black)) == nil)
    }

    @Test func aDeepColourIsLiftedToShowOnBlack() throws {
        // Saturated but dark enough to pass the filter, then lifted to 60% brightness.
        let tone = try #require(AppTone.tone(of: icon(NSColor(hue: 0.62, saturation: 0.9, brightness: 0.4, alpha: 1))))
        #expect(tone.brightnessComponent >= 0.59)
    }
}
