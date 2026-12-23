import AppKit
import Carbon.HIToolbox

/// One system-wide shortcut. Carbon's hot key API needs no Accessibility or Input Monitoring permission.
@MainActor
final class HotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Returns an explanation if the shortcut can't be used.
    func register(_ text: String) -> String? {
        unregister()
        guard !text.isEmpty else { return nil }
        guard let shortcut = try? Shortcut(parsing: text) else { return "“\(text)” isn't a shortcut." }
        if Self.isUsedBySystem(shortcut) {
            return "\(shortcut.symbols) is already used by macOS. Choose another shortcut."
        }
        let id = EventHotKeyID(signature: 0x41534B41, id: 1)
        // Exclusive, so that a shortcut another app holds fails here instead of triggering both.
        let status = RegisterEventHotKey(shortcut.keyCode, UInt32(shortcut.modifiers.rawValue), id, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &reference)
        switch Int(status) {
        case Int(noErr): return nil
        case eventHotKeyExistsErr: return "\(shortcut.symbols) is already used by another app. Choose another shortcut."
        default: return "\(shortcut.symbols) couldn't be set up (error \(status)). Choose another shortcut."
        }
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    private static func isUsedBySystem(_ shortcut: Shortcut) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains { key in
            key[kHISymbolicHotKeyEnabled] as? Bool == true
                && (key[kHISymbolicHotKeyCode] as? NSNumber)?.uint32Value == shortcut.keyCode
                && (key[kHISymbolicHotKeyModifiers] as? NSNumber)?.intValue == shortcut.modifiers.rawValue
        }
    }
}
