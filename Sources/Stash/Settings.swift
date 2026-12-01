import AppKit
import Carbon.HIToolbox
import Combine

enum ShakeSensitivity: Int, CaseIterable, Identifiable {
    case light, normal, firm

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .light: "Gentle"
        case .normal: "Normal"
        case .firm: "Firm"
        }
    }

    var params: ShakeDetector.Params {
        switch self {
        case .light: .init(reversals: 2, minStroke: 16, minBacktrack: 10, window: 1.1, maxStrokeTime: 0.5)
        case .normal: .init(reversals: 3, minStroke: 20, minBacktrack: 12, window: 1.1, maxStrokeTime: 0.45)
        case .firm: .init(reversals: 4, minStroke: 32, minBacktrack: 20, window: 1.0, maxStrokeTime: 0.4)
        }
    }
}

struct KeyCombo: Equatable {
    var keyCode: UInt32
    var modifiers: NSEvent.ModifierFlags

    static let fallback = KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: [.control, .option])

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if modifiers.contains(.command) { m |= UInt32(cmdKey) }
        if modifiers.contains(.option) { m |= UInt32(optionKey) }
        if modifiers.contains(.control) { m |= UInt32(controlKey) }
        if modifiers.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    var modifierSymbols: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s
    }

    var display: String { modifierSymbols + KeyNames.name(for: keyCode) }

    /// Key equivalent usable in NSMenuItem (only for simple keys).
    var menuKeyEquivalent: String? {
        if keyCode == UInt32(kVK_Space) { return " " }
        guard let name = KeyNames.ansi[Int(keyCode)], name.count == 1 else { return nil }
        return name.lowercased()
    }
}

enum KeyNames {
    static func name(for code: UInt32) -> String {
        if let s = special[Int(code)] { return s }
        if let s = ansi[Int(code)] { return s }
        return "#\(code)"
    }

    static let ansi: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Backslash: "\\", kVK_ANSI_Comma: ",",
        kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
    ]

    static let special: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Keys {
        static let shake = "shakeEnabled"
        static let sensitivity = "shakeSensitivity"
        static let remove = "removeAfterDragOut"
        static let closeUnused = "closeUnusedShelves"
        static let hotKeyEnabled = "hotKeyEnabled"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyMods = "hotKeyModifiers"
    }

    private let defaults = UserDefaults.standard

    @Published var shakeEnabled: Bool { didSet { defaults.set(shakeEnabled, forKey: Keys.shake) } }
    @Published var sensitivity: ShakeSensitivity { didSet { defaults.set(sensitivity.rawValue, forKey: Keys.sensitivity) } }
    @Published var removeAfterDragOut: Bool { didSet { defaults.set(removeAfterDragOut, forKey: Keys.remove) } }
    @Published var closeUnusedShelves: Bool { didSet { defaults.set(closeUnusedShelves, forKey: Keys.closeUnused) } }
    @Published var hotKeyEnabled: Bool {
        didSet {
            defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled)
            HotKeyCenter.shared.apply()
        }
    }
    @Published var hotKey: KeyCombo {
        didSet {
            defaults.set(Int(hotKey.keyCode), forKey: Keys.hotKeyCode)
            defaults.set(Int(hotKey.modifiers.rawValue), forKey: Keys.hotKeyMods)
            HotKeyCenter.shared.apply()
        }
    }

    private init() {
        defaults.register(defaults: [
            Keys.shake: true,
            Keys.sensitivity: ShakeSensitivity.normal.rawValue,
            Keys.remove: true,
            Keys.closeUnused: true,
            Keys.hotKeyEnabled: true,
            Keys.hotKeyCode: Int(KeyCombo.fallback.keyCode),
            Keys.hotKeyMods: Int(KeyCombo.fallback.modifiers.rawValue),
        ])
        shakeEnabled = defaults.bool(forKey: Keys.shake)
        sensitivity = ShakeSensitivity(rawValue: defaults.integer(forKey: Keys.sensitivity)) ?? .normal
        removeAfterDragOut = defaults.bool(forKey: Keys.remove)
        closeUnusedShelves = defaults.bool(forKey: Keys.closeUnused)
        hotKeyEnabled = defaults.bool(forKey: Keys.hotKeyEnabled)
        hotKey = KeyCombo(
            keyCode: UInt32(defaults.integer(forKey: Keys.hotKeyCode)),
            modifiers: NSEvent.ModifierFlags(rawValue: UInt(defaults.integer(forKey: Keys.hotKeyMods)))
        )
    }
}
