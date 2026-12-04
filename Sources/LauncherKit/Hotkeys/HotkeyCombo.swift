/// A hotkey as macOS registers it: a virtual key code and modifier bits, made
/// from the accelerator text the core keeps ("Alt+Space", "Control+Alt+L").
///
/// Key codes are positions on the keyboard (the ANSI layout's names), not the
/// characters typed, so a hotkey doesn't change with the keyboard layout or
/// with what ⌥ makes a key type. Which accelerators are allowed is the core's
/// to decide; this only says how one is registered, or nil when it names
/// something that can't be.
public struct HotkeyCombo: Equatable, Hashable, Sendable {
    /// The virtual key code (`kVK_*`).
    public let keyCode: UInt32
    /// Carbon modifier bits (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Carbon's modifier bits, as in Events.h.
    public enum Modifier {
        public static let command: UInt32 = 1 << 8
        public static let shift: UInt32 = 1 << 9
        public static let option: UInt32 = 1 << 11
        public static let control: UInt32 = 1 << 12
    }

    /// The combination an accelerator names: modifiers from Command, Control,
    /// Alt and Shift (CommandOrControl and Option are read as Command and Alt),
    /// then one key. Nil for text that names no key this Mac has.
    public init?(accelerator: String) {
        let parts = accelerator.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let key = parts.last, let code = Self.keyCodes[key] else { return nil }
        var modifiers: UInt32 = 0
        for part in parts.dropLast() {
            guard let bit = Self.modifierBits[part] else { return nil }
            modifiers |= bit
        }
        self.init(keyCode: code, modifiers: modifiers)
    }

    /// An accelerator as macOS shows a shortcut, as the reference's
    /// formatAccelerator does: "Control+Alt+L" → "⌃⌥L", modifiers in ⌃⌥⇧⌘
    /// order.
    public static func display(_ accelerator: String) -> String {
        var parts = accelerator.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        let key = parts.popLast() ?? ""
        let order: [(String, String)] = [("Control", "⌃"), ("Alt", "⌥"), ("Shift", "⇧"), ("Command", "⌘")]
        let modifiers = order.filter { parts.contains($0.0) }.map(\.1).joined()
        let keys = ["Return": "↩", "Backspace": "⌫", "Delete": "⌦", "Tab": "⇥",
                    "Up": "↑", "Down": "↓", "Left": "←", "Right": "→"]
        return modifiers + (keys[key] ?? key)
    }

    /// The accelerator a key press makes, as the reference's
    /// acceleratorFromKey writes it: modifiers in Command, Control, Alt,
    /// Shift order, then the key by its place on the keyboard. Nil for a key
    /// no accelerator names, or without ⌘, ⌃ or ⌥ (Shift alone would take
    /// that capital from every app) unless it is a function key.
    public static func accelerator(
        keyCode: UInt32, command: Bool, control: Bool, option: Bool, shift: Bool
    ) -> String? {
        guard let key = keyNames[keyCode] else { return nil }
        let strong = command || control || option
        let function = key.count > 1 && key.hasPrefix("F") && Int(key.dropFirst()) != nil
        guard strong || function else { return nil }
        let modifiers = [(command, "Command"), (control, "Control"), (option, "Alt"), (shift, "Shift")]
            .filter(\.0).map(\.1)
        return (modifiers + [key]).joined(separator: "+")
    }

    /// Each key code's name in an accelerator.
    static let keyNames: [UInt32: String] = Dictionary(keyCodes.map { ($0.value, $0.key) }) { first, _ in first }

    private static let modifierBits: [String: UInt32] = [
        "Command": Modifier.command, "Cmd": Modifier.command,
        "CommandOrControl": Modifier.command, "CmdOrCtrl": Modifier.command,
        "Control": Modifier.control, "Ctrl": Modifier.control,
        "Alt": Modifier.option, "Option": Modifier.option,
        "Shift": Modifier.shift,
    ]

    /// Every key an accelerator may end in, by its virtual key code. F21–F24
    /// have none on a Mac keyboard.
    static let keyCodes: [String: UInt32] = [
        "A": 0x00, "S": 0x01, "D": 0x02, "F": 0x03, "H": 0x04, "G": 0x05,
        "Z": 0x06, "X": 0x07, "C": 0x08, "V": 0x09, "B": 0x0B, "Q": 0x0C,
        "W": 0x0D, "E": 0x0E, "R": 0x0F, "Y": 0x10, "T": 0x11, "1": 0x12,
        "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
        "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E,
        "O": 0x1F, "U": 0x20, "[": 0x21, "I": 0x22, "P": 0x23, "Return": 0x24,
        "L": 0x25, "J": 0x26, "'": 0x27, "K": 0x28, ";": 0x29, "\\": 0x2A,
        ",": 0x2B, "/": 0x2C, "N": 0x2D, "M": 0x2E, ".": 0x2F, "Tab": 0x30,
        "Space": 0x31, "`": 0x32, "Backspace": 0x33,
        "F17": 0x40, "F18": 0x4F, "F19": 0x50, "F20": 0x5A,
        "F5": 0x60, "F6": 0x61, "F7": 0x62, "F3": 0x63, "F8": 0x64, "F9": 0x65,
        "F11": 0x67, "F13": 0x69, "F16": 0x6A, "F14": 0x6B, "F10": 0x6D,
        "F12": 0x6F, "F15": 0x71, "Home": 0x73, "PageUp": 0x74, "Delete": 0x75,
        "F4": 0x76, "End": 0x77, "F2": 0x78, "PageDown": 0x79, "F1": 0x7A,
        "Left": 0x7B, "Right": 0x7C, "Down": 0x7D, "Up": 0x7E,
    ]
}
