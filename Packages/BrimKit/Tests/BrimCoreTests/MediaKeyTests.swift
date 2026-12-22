import Testing
@testable import BrimCore

struct MediaKeyTests {
    /// Builds `data1` the way macOS does: code << 16 | state << 8 | repeat.
    private func data1(code: Int, down: Bool, repeating: Bool = false) -> Int {
        code << 16 | (down ? 0xA : 0xB) << 8 | (repeating ? 1 : 0)
    }

    @Test func decodesVolumeAndBrightnessKeys() {
        #expect(MediaKeyPress.decode(data1: data1(code: 0, down: true), optionShift: false)
                == MediaKeyPress(key: .volumeUp, isDown: true))
        #expect(MediaKeyPress.decode(data1: data1(code: 1, down: false), optionShift: false)
                == MediaKeyPress(key: .volumeDown, isDown: false))
        #expect(MediaKeyPress.decode(data1: data1(code: 7, down: true), optionShift: false)?.key == .mute)
        #expect(MediaKeyPress.decode(data1: data1(code: 2, down: true, repeating: true), optionShift: true)
                == MediaKeyPress(key: .brightnessUp, isDown: true, isRepeat: true, fine: true))
        #expect(MediaKeyPress.decode(data1: data1(code: 3, down: true), optionShift: false)?.key == .brightnessDown)
    }

    /// 2026-11-23 (first found in 0.19.4): ⌘ or ⌃ on a brightness key is macOS's own shortcut.
    @Test func commandOrControlOnBrightnessIsMacOSsShortcut() {
        let mirroring = MediaKeyPress.decode(data1: data1(code: 3, down: true), optionShift: false, command: true)
        #expect(mirroring?.isMacOSShortcut == true)                                        // ⌘ + Brightness Down: mirroring
        #expect(MediaKeyPress(key: .brightnessUp, isDown: true, command: true).isMacOSShortcut)
        #expect(MediaKeyPress(key: .brightnessDown, isDown: true, control: true).isMacOSShortcut)  // external display
        #expect(MediaKeyPress(key: .brightnessUp, isDown: true, fine: true, control: true).isMacOSShortcut)
        let fine = MediaKeyPress.decode(data1: data1(code: 3, down: true), optionShift: true)
        #expect(fine?.isMacOSShortcut == false && fine?.fine == true)                      // ⌥⇧ stays Brim's small step
        #expect(MediaKeyPress(key: .brightnessDown, isDown: true).isMacOSShortcut == false)
        #expect(MediaKeyPress(key: .volumeDown, isDown: true, command: true).isMacOSShortcut == false)
        #expect(MediaKeyPress(key: .volumeUp, isDown: true, control: true).isMacOSShortcut == false)  // ⌃ volume: Brim's
    }

    @Test func leavesOtherKeysToMacOS() {
        #expect(MediaKeyPress.decode(data1: data1(code: 16, down: true), optionShift: false) == nil)  // play/pause
        #expect(MediaKeyPress.decode(data1: data1(code: 21, down: true), optionShift: false) == nil)  // keyboard light
    }

    @Test func stepsASegmentOrAQuarterWithOptionShift() {
        #expect(LevelStep.next(from: 0.45, up: true, fine: false) == 0.5)      // in-between snaps up to the grid (8/16)
        #expect(LevelStep.next(from: 0.45, up: false, fine: false) == 0.4375)  // … or down (7/16)
        #expect(LevelStep.next(from: 0.5, up: true, fine: false) == 0.5625)    // on the grid: one segment
        #expect(LevelStep.next(from: 0.5, up: false, fine: false) == 0.4375)
        #expect(LevelStep.next(from: 0.5, up: true, fine: true) == 0.515625)   // ⌥⇧: a quarter segment (1/64)
        #expect(LevelStep.next(from: 0.515625, up: false, fine: true) == 0.5)
        #expect(LevelStep.next(from: 0.45, up: true, fine: true) == 0.453125)  // in-between, fine: the next 64th (28.8 → 29)
        #expect(LevelStep.next(from: 0.97, up: true, fine: false) == 1)        // never past 100%
        #expect(LevelStep.next(from: 0.01, up: false, fine: false) == 0)       // never below 0%
        #expect(LevelStep.next(from: 1, up: true, fine: true) == 1)
    }

    @Test func levelsStoredAsFloat32StillMoveAFullStep() {
        // CoreAudio returned 0.79999995 for 80% on your Mac (self-test run 2); 0.8125 (13/16) the same way: a press must
        // still move a whole step.
        let thirteen = Double(Float(0.8125) - Float.ulpOfOne)
        #expect(LevelStep.next(from: thirteen, up: true, fine: false) == 0.875)
        #expect(LevelStep.next(from: thirteen, up: false, fine: false) == 0.75)
        #expect(LevelStep.next(from: thirteen, up: true, fine: true) == 0.828125)
        #expect(LevelStep.next(from: thirteen, up: false, fine: true) == 0.796875)
        #expect(LevelStep.next(from: 0.79999995231628418, up: true, fine: false) == 0.8125)
    }

    @Test func wholePercentAppsNeverGetStuck() {
        // Spotify keeps 52%: a quarter step down lands on 51.56%, which it would round back to 52.
        #expect(LevelStep.nextWholePercent(from: 0.52, up: false, fine: true) == 0.5)
        #expect(LevelStep.nextWholePercent(from: 0.52, up: true, fine: true) == 0.53125)
        #expect(LevelStep.nextWholePercent(from: 0.5, up: true, fine: false) == 0.5625)
        #expect(LevelStep.nextWholePercent(from: 0, up: false, fine: true) == 0)
    }
}
