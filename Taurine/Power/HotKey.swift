import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut: a key and its modifiers, as Carbon wants them
struct HotKeyCombo: Codable, Equatable, Sendable {
    var keyCode: UInt32
    /// Carbon modifier flags (cmdKey, optionKey, controlKey, shiftKey)
    var modifiers: UInt32
    /// The key as typed when it was recorded, e.g. "T"
    var key: String

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// From a key press; nil without ⌘, ⌥ or ⌃ (a lone key would steal typing)
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        let code = UInt32(event.keyCode)
        let name = Self.specialKeys[Int(code)]
            ?? event.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
        self.init(keyCode: code, modifiers: carbon, key: name.isEmpty ? "?" : name)
    }

    /// "⌃⌥⌘T", in the order macOS menus use
    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + key
    }

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20",
    ]
}

/// A system-wide shortcut through Carbon's RegisterEventHotKey, which needs
/// no permissions. One shortcut at a time.
@MainActor
final class HotKey {
    static let shared = HotKey()

    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    fileprivate var action: (() -> Void)?

    /// Registers `combo` (or clears it with nil). Returns false if macOS
    /// refused, usually because another app already has that shortcut.
    @discardableResult
    func register(_ combo: HotKeyCombo?, action: @escaping () -> Void) -> Bool {
        unregister()
        guard let combo else { return true }
        self.action = action
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x5441_5552), id: 1)   // 'TAUR'
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &reference)
        return status == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            // Carbon calls this on the main thread
            MainActor.assumeIsolated { HotKey.shared.action?() }
            return noErr
        }, 1, &type, nil, &handler)
    }
}
