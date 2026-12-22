import AppKit
import CoreAudio
import Synchronization
import BrimCore

/// One app turned down without touching the others (your ask, 2026-12-10: Dia, IINA, Claude, YouTube Music…).
///
/// How: a CoreAudio process tap on the app (and its helpers) that mutes it at the source and hands Brim its sound;
/// Brim plays that sound to your output at your level, through a private aggregate device (the tap plus the output).
/// Only while an app is under 100% or muted: at 100% the tap goes and the app plays as before, with nothing in
/// between. Everything Brim made belongs to Brim's process, so if Brim quits or crashes, macOS removes it and every
/// app plays normally again. Nothing is recorded or saved: the sound only passes through, a few milliseconds at a time.
///
/// Needs macOS's "record system audio" permission (asked the first time you turn an app down). An output that also
/// records (a USB headset, a virtual device) is refused: Brim never opens a microphone. Your earbuds and the Mac's
/// speakers are output-only devices (checked 2026-12-11), so they work.
@MainActor
public final class CoreAudioAppTaps: AppAudioService {
    public var onChange: (() -> Void)?
    private var taps: [String: AppTap] = [:]
    private var listened: Set<AudioObjectID> = []
    private var started = false
    private let ioQueue = DispatchQueue(label: "com.theojones.Brim.appVolume", qos: .userInteractive)

    public init() {}

    public func start() {
        guard !started else { return }
        started = true
        let system = AudioObjectID(kAudioObjectSystemObject)
        listen(system, kAudioHardwarePropertyProcessObjectList) { $0.onChange?() }
        // A new output: every tap was playing to the old one. Drop them; the store sets them up again on the new one.
        listen(system, kAudioHardwarePropertyDefaultOutputDevice) { me in
            me.taps.values.forEach { $0.stop() }
            me.taps.removeAll()
            Log.app.notice("App volume: output changed, taps rebuilt")
            me.onChange?()
        }
    }

    public func apps() -> [AudioApp] {
        let objects = Self.processObjects()
        var byApp: [String: (processes: [UInt32], playing: Bool)] = [:]
        for object in objects {
            let pid: pid_t = Self.read(object, kAudioProcessPropertyPID, 0)
            guard pid > 0, let app = NSRunningApplication(processIdentifier: Self.responsible(for: pid)),
                  app.activationPolicy == .regular, let bundleID = app.bundleIdentifier else { continue }
            let output: UInt32 = Self.read(object, kAudioProcessPropertyIsRunningOutput, 0)
            byApp[bundleID, default: ([], false)].processes.append(object)
            if output != 0 { byApp[bundleID]?.playing = true }
            if !listened.contains(object) {
                listened.insert(object)
                listen(object, kAudioProcessPropertyIsRunningOutput) { $0.onChange?() }
            }
        }
        listened.formIntersection(objects)
        return byApp.map { AudioApp(bundleID: $0.key, processes: $0.value.processes.sorted(), isPlaying: $0.value.playing) }
    }

    public func access() -> AppAudioAccess { AudioCapturePermission.status() }

    public func requestAccess() async -> Bool { await AudioCapturePermission.request() }

    public func setGain(_ gain: Float, for app: AudioApp) -> AppGainResult {
        if gain >= 0.999 {
            if let tap = taps.removeValue(forKey: app.bundleID) {
                tap.stop()
                Log.app.notice("App volume: \(app.bundleID, privacy: .public) back to untouched")
            }
            return .done
        }
        guard access() == .allowed, !app.processes.isEmpty, let output = Self.defaultOutput() else { return .failed }
        if let tap = taps[app.bundleID], tap.processes == app.processes, tap.output == output {
            tap.gain = gain
            return .done
        }
        taps.removeValue(forKey: app.bundleID)?.stop()
        guard Self.streamCount(output, scope: kAudioObjectPropertyScopeInput) == 0 else { return .outputHasInput }
        guard let tap = AppTap(processes: app.processes, output: output, gain: gain, queue: ioQueue) else {
            Log.app.error("App volume: couldn't set up \(app.bundleID, privacy: .public)")
            return .failed
        }
        taps[app.bundleID] = tap
        Log.app.notice("App volume: \(app.bundleID, privacy: .public) through Brim (\(app.processes.count) processes)")
        return .done
    }

    // MARK: - CoreAudio

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        _ changed: @escaping @MainActor (CoreAudioAppTaps) -> Void) {
        var address = Self.address(selector)
        AudioObjectAddPropertyListenerBlock(object, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                changed(self)
            }
        }
    }

    nonisolated static func address(_ selector: AudioObjectPropertySelector,
                                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Plain values only (BitwiseCopyable): CoreAudio writes raw bytes into `value`, which would corrupt a reference.
    nonisolated static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T) -> T {
        var address = address(selector)
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : fallback
    }

    private static func processObjects() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    private static func defaultOutput() -> AudioObjectID? {
        let device: AudioObjectID = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                                         AudioObjectID(kAudioObjectUnknown))
        return device == kAudioObjectUnknown ? nil : device
    }

    nonisolated static func streamCount(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var address = address(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr else { return 0 }
        return Int(size) / MemoryLayout<AudioStreamID>.size
    }

    /// The app a helper works for (Dia's renderer → Dia, WebKit's GPU process → Safari).
    private static func responsible(for pid: pid_t) -> pid_t {
        typealias Responsible = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return pid }
        let owner = unsafeBitCast(symbol, to: Responsible.self)(pid)
        return owner > 0 ? owner : pid
    }
}

/// The level the sound thread reads, as a float's bits (one atomic word: no locks on the sound thread).
private final class Gain: Sendable {
    private let bits: Atomic<UInt32>
    init(_ value: Float) { bits = Atomic(value.bitPattern) }
    var value: Float {
        get { Float(bitPattern: bits.load(ordering: .relaxed)) }
        set { bits.store(newValue.bitPattern, ordering: .relaxed) }
    }
}

/// One app's tap, its aggregate device and the IO block that copies its sound to the output at your level.
private final class AppTap {
    let processes: [UInt32]
    let output: AudioObjectID
    private let level: Gain
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?

    var gain: Float {
        get { level.value }
        set { level.value = newValue }
    }

    init?(processes: [UInt32], output: AudioObjectID, gain: Float, queue: DispatchQueue) {
        self.processes = processes
        self.output = output
        level = Gain(gain)
        guard let outputUID = Self.uid(of: output), Self.outputIsFloat(output) else { return nil }

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Brim app volume"
        description.isPrivate = true
        description.muteBehavior = CATapMuteBehavior.mutedWhenTapped
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != kAudioObjectUnknown else { return nil }

        var format = AudioStreamBasicDescription()
        var formatAddress = CoreAudioAppTaps.address(kAudioTapPropertyFormat)
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap, &formatAddress, 0, nil, &formatSize, &format) == noErr,
              Self.isFloat32(format) else {
            stop()
            return nil
        }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Brim app volume",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate) == noErr,
              aggregate != kAudioObjectUnknown else {
            stop()
            return nil
        }

        let level = self.level
        let block: AudioDeviceIOBlock = { _, input, _, output, _ in
            Self.copy(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)),
                      to: UnsafeMutableAudioBufferListPointer(output), gain: level.value)
        }
        guard AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue, block) == noErr, let proc,
              AudioDeviceStart(aggregate, proc) == noErr else {
            stop()
            return nil
        }
    }

    /// Safe to call twice; each step only undoes what was made.
    func stop() {
        if let proc {
            AudioDeviceStop(aggregate, proc)
            AudioDeviceDestroyIOProcID(aggregate, proc)
            self.proc = nil
        }
        if aggregate != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = AudioObjectID(kAudioObjectUnknown)
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }

    /// On the sound thread: the tap's sound (interleaved, or one buffer per channel) into the output's buffers, each
    /// output channel from the matching tap channel (mono fills both), times your level; anything left over is silence.
    private static func copy(_ input: UnsafeMutableAudioBufferListPointer, to output: UnsafeMutableAudioBufferListPointer,
                             gain: Float) {
        let interleaved = input.count == 1
        let inChannels = interleaved ? Int(max(input.first?.mNumberChannels ?? 0, 1)) : input.count
        let inFrames: Int = {
            guard let first = input.first, first.mData != nil else { return 0 }
            return Int(first.mDataByteSize) / (MemoryLayout<Float>.size * (interleaved ? inChannels : 1))
        }()
        var base = 0
        for index in 0..<output.count {
            let buffer = output[index]
            guard let out = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let channels = Int(max(buffer.mNumberChannels, 1))
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            let shared = min(frames, inFrames)
            for channel in 0..<channels {
                let source = min(base + channel, inChannels - 1)
                guard let data = (interleaved ? input[0] : input[source]).mData?.assumingMemoryBound(to: Float.self) else {
                    for frame in 0..<frames { out[frame * channels + channel] = 0 }
                    continue
                }
                if interleaved {
                    for frame in 0..<shared { out[frame * channels + channel] = data[frame * inChannels + source] * gain }
                } else {
                    for frame in 0..<shared { out[frame * channels + channel] = data[frame] * gain }
                }
                for frame in shared..<max(frames, shared) { out[frame * channels + channel] = 0 }
            }
            base += channels
        }
    }

    private static func isFloat32(_ format: AudioStreamBasicDescription) -> Bool {
        format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
            && format.mBitsPerChannel == 32
    }

    /// The output's streams carry 32-bit floats to Brim (the usual case); anything else is refused, not guessed at.
    private static func outputIsFloat(_ device: AudioObjectID) -> Bool {
        var address = CoreAudioAppTaps.address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr else { return false }
        return streams.allSatisfy { stream in
            var format = AudioStreamBasicDescription()
            var formatAddress = CoreAudioAppTaps.address(kAudioStreamPropertyVirtualFormat)
            var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            return AudioObjectGetPropertyData(stream, &formatAddress, 0, nil, &formatSize, &format) == noErr
                && isFloat32(format)
        }
    }

    private static func uid(of device: AudioObjectID) -> String? {
        var address = CoreAudioAppTaps.address(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}

/// macOS's "record system audio" permission. There's no public way to ask or check it, so this uses the TCC calls
/// Apple's own sample apps use (the question macOS shows is still macOS's, and you answer it).
enum AudioCapturePermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping (Bool) -> Void) -> Void
    private static let service = "kTCCServiceAudioCapture" as CFString
    nonisolated(unsafe) private static let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    static func status() -> AppAudioAccess {
        guard let framework, let symbol = dlsym(framework, "TCCAccessPreflight") else { return .notAsked }
        switch unsafeBitCast(symbol, to: Preflight.self)(service, nil) {
        case 0: return .allowed
        case 1: return .denied
        default: return .notAsked
        }
    }

    static func request() async -> Bool {
        guard let framework, let symbol = dlsym(framework, "TCCAccessRequest") else { return false }
        let ask = unsafeBitCast(symbol, to: Request.self)
        return await withCheckedContinuation { continuation in
            ask(service, nil) { granted in continuation.resume(returning: granted) }
        }
    }
}
