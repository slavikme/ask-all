import Foundation

/// A global keyboard shortcut, stored as text such as `option+shift+space`.
struct Shortcut: Equatable, Sendable {
    struct Modifiers: OptionSet, Sendable, Hashable {
        var rawValue: Int
        // The values Carbon's hot key API uses.
        static let command = Modifiers(rawValue: 0x0100)
        static let shift = Modifiers(rawValue: 0x0200)
        static let option = Modifiers(rawValue: 0x0800)
        static let control = Modifiers(rawValue: 0x1000)
    }

    var keyCode: UInt32
    var modifiers: Modifiers

    init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(parsing text: String) throws {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var modifiers: Modifiers = []
        for part in parts.dropLast() {
            switch part {
            case "command", "cmd": modifiers.insert(.command)
            case "shift": modifiers.insert(.shift)
            case "option", "alt", "opt": modifiers.insert(.option)
            case "control", "ctrl": modifiers.insert(.control)
            default: throw SettingsError("shortcut: \"\(part)\" is not a modifier. Use control, option, shift or command.")
            }
        }
        guard let last = parts.last, let code = Self.keys[last] else {
            throw SettingsError("shortcut: \"\(parts.last ?? "")\" is not a key name.")
        }
        self.init(keyCode: code, modifiers: modifiers)
        guard isUsable else { throw SettingsError("shortcut: add control, option or command, so normal typing still works.") }
    }

    /// A shortcut must not swallow ordinary typing. Function keys are fine alone.
    var isUsable: Bool {
        !modifiers.isDisjoint(with: [.command, .option, .control]) || (Self.name(for: keyCode)?.first == "f" && Self.name(for: keyCode)!.count > 1)
    }

    var text: String? {
        guard let key = Self.name(for: keyCode) else { return nil }
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("control") }
        if modifiers.contains(.option) { parts.append("option") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("command") }
        return (parts + [key]).joined(separator: "+")
    }

    var symbols: String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result + (Self.name(for: keyCode) ?? "?").capitalized
    }

    private static func name(for code: UInt32) -> String? { keys.first { $0.value == code }?.key }

    /// Positions on the keyboard, named as on a US layout.
    static let keys: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "equal": 24, "9": 25,
        "7": 26, "minus": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
        "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48,
        "space": 49, "`": 50, "delete": 51, "escape": 53, "f17": 64, "f18": 79, "f19": 80, "f20": 90, "f5": 96, "f6": 97,
        "f7": 98, "f3": 99, "f8": 100, "f9": 101, "f11": 103, "f13": 105, "f16": 106, "f14": 107, "f10": 109, "f12": 111,
        "f15": 113, "home": 115, "pageup": 116, "f4": 118, "end": 119, "f2": 120, "pagedown": 121, "f1": 122,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]
}
