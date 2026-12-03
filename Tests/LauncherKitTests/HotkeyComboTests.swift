import Testing

@testable import LauncherKit

@Suite struct HotkeyComboTests {
    typealias M = HotkeyCombo.Modifier

    @Test func defaultAndFallback() {
        #expect(HotkeyCombo(accelerator: "Alt+Space") == HotkeyCombo(keyCode: 49, modifiers: M.option))
        #expect(
            HotkeyCombo(accelerator: "Control+Alt+Space")
                == HotkeyCombo(keyCode: 49, modifiers: M.control | M.option))
    }

    @Test func lettersDigitsAndFunctionKeysByPosition() {
        #expect(HotkeyCombo(accelerator: "Command+Shift+L") == HotkeyCombo(keyCode: 37, modifiers: M.command | M.shift))
        #expect(HotkeyCombo(accelerator: "Control+Alt+G")?.keyCode == 5)
        #expect(HotkeyCombo(accelerator: "Command+1")?.keyCode == 18)
        #expect(HotkeyCombo(accelerator: "F5") == HotkeyCombo(keyCode: 96, modifiers: 0))
        #expect(HotkeyCombo(accelerator: "Alt+=")?.keyCode == 24)
        #expect(HotkeyCombo(accelerator: "Command+Return")?.keyCode == 36)
    }

    @Test func everyKeyTheReferenceAllowsHasACodeExceptF21ToF24() {
        let named = ["Space", "Tab", "Return", "Backspace", "Delete", "Up", "Down", "Left", "Right",
                     "Home", "End", "PageUp", "PageDown", "-", "=", "[", "]", "\\", ";", "'", ",", ".",
                     "/", "`"]
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".map(String.init)
        let functionKeys = (1...20).map { "F\($0)" }
        for key in named + letters + functionKeys {
            #expect(HotkeyCombo(accelerator: "Alt+\(key)") != nil, "\(key)")
        }
        let codes = (named + letters + functionKeys).compactMap { HotkeyCombo.keyCodes[$0] }
        #expect(Set(codes).count == codes.count)
        for key in ["F21", "F24"] { #expect(HotkeyCombo(accelerator: key) == nil) }
    }

    @Test func textThatNamesNoKey() {
        #expect(HotkeyCombo(accelerator: "") == nil)
        #expect(HotkeyCombo(accelerator: "Alt+") == nil)
        #expect(HotkeyCombo(accelerator: "Hyper+A") == nil)
        #expect(HotkeyCombo(accelerator: "Alt+Plus") == nil)
    }

    /// As the reference's formatAccelerator shows them.
    @Test func display() {
        #expect(HotkeyCombo.display("Alt+Space") == "⌥Space")
        #expect(HotkeyCombo.display("Control+Alt+L") == "⌃⌥L")
        #expect(HotkeyCombo.display("Command+Control+Alt+Shift+Return") == "⌃⌥⇧⌘↩")
        #expect(HotkeyCombo.display("Command+Up") == "⌘↑")
        #expect(HotkeyCombo.display("F5") == "F5")
    }
}
