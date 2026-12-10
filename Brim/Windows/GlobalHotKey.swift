import AppKit
import Carbon.HIToolbox
import os
import BrimCore
import BrimSystem

/// A shortcut that works in any app: ⌥⌘, opens Settings (your ask, 2026-11-17), ⌃⌥N opens Quick add (2026-11-26).
/// Settings → Keyboard turns each one off.
///
/// A Carbon hot key: macOS hands Brim just this one combination, wherever you are, with no permission to ask (unlike
/// the volume keys, which need Accessibility). If another app registered it first, macOS refuses it and Settings says
/// so. Each one checks the key's ID, so pressing one never runs the other.
@MainActor
final class GlobalHotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    /// The character typed on your layout (",", "n"), not a fixed key: Dvorak and AZERTY move it.
    private let character: Character
    private let fallbackKey: Int
    private let modifiers: Int
    private let name: String
    nonisolated private let number: UInt32
    /// Whether it's wanted (Settings → Keyboard), so a layout change can register it again.
    private var wanted = false
    private var layoutObserver: NSObjectProtocol?

    static let signature = OSType(0x4252_4D53)  // 'BRMS'

    init(name: String, character: Character, fallbackKey: Int, modifiers: Int, number: UInt32,
         action: @escaping () -> Void) {
        self.name = name
        self.character = character
        self.fallbackKey = fallbackKey
        self.modifiers = modifiers
        self.number = number
        self.action = action
        // Switching keyboard layouts moves the key that types it: register it again on the new one.
        layoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: KeyboardLayout.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.wanted else { return }
                self.unregister()
                self.setEnabled(true)
            }
        }
    }

    /// ⌥⌘, : Settings.
    static func settings(action: @escaping () -> Void) -> GlobalHotKey {
        GlobalHotKey(name: "⌥⌘,", character: ",", fallbackKey: kVK_ANSI_Comma, modifiers: cmdKey | optionKey,
                     number: 1, action: action)
    }

    /// ⌃⌥N : Quick add ("N" for new; ⌃⌥ because apps rarely use it, so Brim takes nothing you rely on).
    static func quickAdd(action: @escaping () -> Void) -> GlobalHotKey {
        GlobalHotKey(name: "⌃⌥N", character: "n", fallbackKey: kVK_ANSI_N, modifiers: controlKey | optionKey,
                     number: 2, action: action)
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    /// On or off; true when it's in the state asked (false: on was asked, and another app has it).
    @discardableResult
    func setEnabled(_ on: Bool) -> Bool {
        wanted = on
        guard on else {
            unregister()
            return true
        }
        guard hotKey == nil else { return true }
        listen()
        var registered: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: number)
        let key = KeyboardLayout.keyCode(typing: character) ?? UInt16(fallbackKey)
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &registered)
        guard status == noErr, let registered else {
            Log.app.notice("\(self.name, privacy: .public): macOS refused it (\(status, privacy: .public)): another app has it")
            return false
        }
        hotKey = registered
        return true
    }

    private func listen() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            let me = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            // Every Brim hot key's handler hears every press: only the one whose ID it is answers.
            guard status == noErr, key.signature == GlobalHotKey.signature, key.id == me.number else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in me.action() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
