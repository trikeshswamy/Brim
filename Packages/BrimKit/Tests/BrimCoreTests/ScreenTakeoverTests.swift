import CoreGraphics
import Testing
@testable import BrimCore

/// Your Mac's numbers, read 2026-12-10: screen 1470 × 956, menu bar 34, safe area 32.
struct ScreenTakeoverTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)

    @Test func iinaLegacyFullScreenCovers() {
        // Below the camera (IINA keeps video out of the notch) and from the very top: both are a takeover.
        #expect(ScreenTakeover.covers(window: CGRect(x: 0, y: 32, width: 1470, height: 924), screen: screen, menuBarHeight: 34))
        #expect(ScreenTakeover.covers(window: CGRect(x: 0, y: 0, width: 1470, height: 956), screen: screen, menuBarHeight: 34))
    }

    @Test func aZoomedWindowDoesNot() {
        // Dia and IINA maximised, as they were on your Mac.
        #expect(!ScreenTakeover.covers(window: CGRect(x: 0, y: 34, width: 1470, height: 922), screen: screen, menuBarHeight: 34))
    }

    @Test func aWindowThatMissesAnEdgeDoesNot() {
        #expect(!ScreenTakeover.covers(window: CGRect(x: 0, y: 0, width: 1200, height: 956), screen: screen, menuBarHeight: 34))
        #expect(!ScreenTakeover.covers(window: CGRect(x: 0, y: 0, width: 1470, height: 700), screen: screen, menuBarHeight: 34))
    }

    @Test func aHidingMenuBarNeverCounts() {
        // With "Automatically hide the menu bar", a zoomed window reaches the top: can't tell, so no.
        #expect(!ScreenTakeover.covers(window: CGRect(x: 0, y: 0, width: 1470, height: 956), screen: screen, menuBarHeight: 0))
    }

    @Test func aSecondScreenToTheRight() {
        let second = CGRect(x: 1470, y: -200, width: 1920, height: 1080)
        #expect(ScreenTakeover.covers(window: CGRect(x: 1470, y: -200, width: 1920, height: 1080), screen: second, menuBarHeight: 25))
        #expect(!ScreenTakeover.covers(window: CGRect(x: 1470, y: -175, width: 1920, height: 1055), screen: second, menuBarHeight: 25))
    }

    /// What IINA's legacy full screen looked like on your Mac (2026-12-11): video at layer 3, a black strip at 24.
    @Test func iinaLiftsItsVideoAboveNormalWindows() {
        let screens = [(frame: screen, menuBar: CGFloat(34))]
        let iina: [ScreenTakeover.Window] = [
            .init(pid: 7, layer: 24, bounds: CGRect(x: 0, y: 0, width: 1470, height: 32)),
            .init(pid: 7, layer: 3, bounds: CGRect(x: 0, y: 32, width: 1470, height: 924)),
        ]
        #expect(ScreenTakeover.frontAppCovers(iina, frontPID: 7, screens: screens))
        // Same windows, but IINA isn't the front app: no.
        #expect(!ScreenTakeover.frontAppCovers(iina, frontPID: 9, screens: screens))
        // IINA zoomed, as before ⌘F: no.
        let zoomed = [ScreenTakeover.Window(pid: 7, layer: 0, bounds: CGRect(x: 0, y: 34, width: 1470, height: 922))]
        #expect(!ScreenTakeover.frontAppCovers(zoomed, frontPID: 7, screens: screens))
        // An invisible window that covers the screen (alpha 0) doesn't count.
        let clear = [ScreenTakeover.Window(pid: 7, layer: 3, alpha: 0, bounds: CGRect(x: 0, y: 0, width: 1470, height: 956))]
        #expect(!ScreenTakeover.frontAppCovers(clear, frontPID: 7, screens: screens))
    }
}
