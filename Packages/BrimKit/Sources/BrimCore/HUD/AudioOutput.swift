import Foundation

/// A sound output macOS can play through (C1: your output picker, approved 2026-09-29).
public struct AudioOutput: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case builtInSpeakers, headphones, airPods, earbuds, speaker, bluetooth, usb, display, airPlay, other
    }

    public var id: UInt32
    public var name: String
    public var kind: Kind

    public init(id: UInt32, name: String, kind: Kind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    /// The iPhone-style symbol for the list.
    public var symbolName: String {
        switch kind {
        case .builtInSpeakers: "laptopcomputer"
        case .headphones: "headphones"
        case .airPods:
            name.localizedCaseInsensitiveContains("max") ? "airpodsmax"
                : name.localizedCaseInsensitiveContains("pro") ? "airpodspro" : "airpods"
        case .earbuds: "earbuds"
        case .speaker: "hifispeaker.fill"
        // A Bluetooth device that says nothing about its shape: on a Mac that's almost always something you wear.
        case .bluetooth: "headphones"
        case .usb: "hifispeaker.2.fill"
        case .display: "tv"
        case .airPlay: "airplayaudio"
        case .other: "speaker.wave.2.fill"
        }
    }

    /// From CoreAudio's transport type (its four letters, e.g. "blue") and the device's name; for Bluetooth also the
    /// minor device class it reports (1 headset, 6 headphones, 5 speaker…), used when the name doesn't say.
    public static func kind(transport: String, name: String, bluetoothMinor: Int? = nil) -> Kind {
        switch transport {
        case "bltn": name.localizedCaseInsensitiveContains("headphone") ? .headphones : .builtInSpeakers
        case "blue", "blea": bluetoothKind(name: name, minor: bluetoothMinor)
        case "usb ": .usb
        case "hdmi", "dprt": .display
        case "airp": .airPlay
        default: .other
        }
    }

    /// Your "OnePlus Nord Buds 3r" showed a speaker (2026-11-26): the name decides first, then the device class.
    static func bluetoothKind(name: String, minor: Int?) -> Kind {
        func has(_ words: String...) -> Bool { words.contains { name.localizedCaseInsensitiveContains($0) } }
        if has("airpods") { return .airPods }
        if has("buds", "earbud", "earphone", "in-ear", "pods") { return .earbuds }
        if has("headphone", "headset") { return .headphones }
        if has("speaker", "soundbar", "sound bar", "boom") { return .speaker }
        switch minor {
        case 1, 2: return .earbuds        // wearable headset / hands-free: buds with a microphone, most of them
        case 6: return .headphones
        case 5, 7, 10: return .speaker    // loudspeaker, portable audio, hi-fi
        default: return .bluetooth
        }
    }
}

/// The outputs and the current one. Live: CoreAudio (no permission); tests: a fake.
@MainActor
public protocol AudioOutputsService: AnyObject {
    func outputs() -> [AudioOutput]
    func currentOutput() -> AudioOutput.ID?
    /// Makes `id` the output for all sound, like choosing it in Control Center.
    func select(_ id: AudioOutput.ID) -> Bool
    /// Called when a device comes or goes, or the current output changes.
    var onChange: (() -> Void)? { get set }
    func start()
}
