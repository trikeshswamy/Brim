import CoreAudio
import Foundation

/// Is a web page playing sound? macOS lists the processes playing sound (CoreAudio process objects, macOS 14.2+; no
/// permission, checked on your Mac 2026-10-26). Safari's pages play through WebKit's own processes
/// (`com.apple.WebKit.GPU`). A muted video makes no sound, so it doesn't count.
enum WebAudioActivity {
    nonisolated static func webKitIsPlaying() -> Bool {
        for process in processes() where flag(process, kAudioProcessPropertyIsRunningOutput) {
            let bundle = bundleID(process) ?? ""
            if bundle.hasPrefix("com.apple.WebKit") || bundle.hasPrefix("com.apple.Safari") { return true }
        }
        return false
    }

    /// Is Safari itself playing sound? WebKit's sound process isn't Safari's child to macOS (its parent is launchd), but
    /// macOS knows which app is responsible for it (checked on your Mac, 2026-12-16: Safari's GPU process → Safari).
    /// Other apps' web views (Mail, the App Store) play through their own WebKit processes and don't count. Where that
    /// question can't be asked, any WebKit sound counts, as in `webKitIsPlaying`.
    nonisolated static func safariIsPlaying(safariPID: pid_t) -> Bool {
        for process in processes() where flag(process, kAudioProcessPropertyIsRunningOutput) {
            let bundle = bundleID(process) ?? ""
            guard bundle.hasPrefix("com.apple.WebKit") || bundle.hasPrefix("com.apple.Safari") else { continue }
            guard let responsible = responsibleFor else { return true }
            let pid = pid(process)
            if pid == safariPID || (pid > 0 && responsible(pid) == safariPID) { return true }
        }
        return false
    }

    /// `responsibility_get_pid_responsible_for_pid` (libsystem, not in the SDK headers); nil if it's ever gone.
    nonisolated private static let responsibleFor: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    nonisolated private static func pid(_ object: AudioObjectID) -> pid_t {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : 0
    }

    nonisolated private static func processes() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    nonisolated private static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    nonisolated private static func bundleID(_ object: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
