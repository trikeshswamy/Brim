/// A volume, mute, or brightness key press, decoded from macOS's media-key event
/// (a "system-defined" event, NX_SYSDEFINED, subtype 8). Brim never sees ordinary typing.
public struct MediaKeyPress: Equatable, Sendable {
    public enum Key: Equatable, Sendable {
        case volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    }

    public var key: Key
    public var isDown: Bool
    /// Held down: macOS sends repeats about 12 times a second.
    public var isRepeat: Bool
    /// Option-Shift held: quarter steps (64 per range), like macOS.
    public var fine: Bool
    /// Control held: the volume keys change only the music app (your pick, 2026-11-17).
    public var control: Bool
    /// Command held (2026-11-23): with a brightness key it's macOS's own shortcut (see `isMacOSShortcut`).
    public var command: Bool

    public init(key: Key, isDown: Bool, isRepeat: Bool = false, fine: Bool = false, control: Bool = false,
                command: Bool = false) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
        self.fine = fine
        self.control = control
        self.command = command
    }

    /// One of macOS's own shortcuts on this key (Apple's "Mac keyboard shortcuts"), which Brim leaves to macOS:
    /// ⌘ + Brightness Down turns display mirroring on and off, and ⌃ + a brightness key (also with ⌥⇧) changes an
    /// external display's brightness. ⌘ + Brightness Up has no shortcut of its own; it goes to macOS too, so
    /// "⌘ or ⌃ on a brightness key" is one plain rule. The volume keys keep ⌃ (the music app's own volume, 0.38)
    /// and have no ⌘ shortcut. First found in 0.19.4 (never reached main); re-done 2026-11-23.
    public var isMacOSShortcut: Bool {
        switch key {
        case .brightnessUp, .brightnessDown: command || control
        case .volumeUp, .volumeDown, .mute: false
        }
    }

    /// `data1` of the event: key code in bits 16–31; state (0xA down, 0xB up) in bits 8–15; repeat in bit 0.
    /// Returns nil for keys Brim leaves to macOS (play/pause, next, keyboard backlight…).
    public static func decode(data1: Int, optionShift: Bool, control: Bool = false,
                              command: Bool = false) -> MediaKeyPress? {
        let code = (data1 & 0xFFFF_0000) >> 16
        let flags = data1 & 0xFFFF
        let key: Key
        switch code {
        case 0: key = .volumeUp        // NX_KEYTYPE_SOUND_UP
        case 1: key = .volumeDown      // NX_KEYTYPE_SOUND_DOWN
        case 2: key = .brightnessUp    // NX_KEYTYPE_BRIGHTNESS_UP
        case 3: key = .brightnessDown  // NX_KEYTYPE_BRIGHTNESS_DOWN
        case 7: key = .mute            // NX_KEYTYPE_MUTE
        default: return nil
        }
        return MediaKeyPress(key: key, isDown: (flags & 0xFF00) >> 8 == 0xA, isRepeat: flags & 0x1 == 1, fine: optionShift,
                             control: control, command: command)
    }
}

/// Brim's volume and brightness steps, macOS's own (your pick, 2026-12-12; was 5% and 2% since 2026-09-29): 16 per
/// range, one segment of the HUD's bar, and 64 with Option-Shift, a quarter of a segment. 5% never lined up with 16
/// segments, so some presses changed nothing you could see. A press moves to the next step in its direction, so an
/// in-between level (set by a slider or another app) snaps onto the grid. Worked out in whole steps (64ths are exact
/// in a Double) to avoid rounding drift.
public enum LevelStep {
    public static let steps = 16
    public static let fineSteps = 64

    public static func next(from level: Double, up: Bool, fine: Bool) -> Double {
        let count = fine ? fineSteps : steps
        let position = level * Double(count)
        // CoreAudio and DisplayServices keep levels as 32-bit floats: 80% can read back as 79.999995%.
        // Within 0.01% of a step counts as on it, so every press moves a full step (found by the self-test).
        let tolerance = 0.0001 * Double(count)
        let next = up ? Int((position + tolerance).rounded(.down)) + 1 : Int((position - tolerance).rounded(.up)) - 1
        return Double(min(max(next, 0), count)) / Double(count)
    }

    /// For an app that keeps its volume in whole percents (Spotify, Music): a quarter step is 1.56%, so one could round
    /// back to the percent it came from and the key would seem stuck. Steps on until the whole percent changes.
    public static func nextWholePercent(from level: Double, up: Bool, fine: Bool) -> Double {
        let start = Int((level * 100).rounded())
        var next = Self.next(from: level, up: up, fine: fine)
        while Int((next * 100).rounded()) == start, next > 0, next < 1 { next = Self.next(from: next, up: up, fine: fine) }
        return next
    }
}
