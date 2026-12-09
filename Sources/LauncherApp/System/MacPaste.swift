#if canImport(AppKit)
import AppKit
import ApplicationServices
import Carbon
import LauncherKit

/// What pasting and reading the selection ask of macOS, as the reference's
/// native part does them: the clipboard's items by type, the app in front,
/// its focused field's selected text (Accessibility), keys posted in the
/// keyboard layout in use, secure input.
@MainActor
final class MacPasteSystem: PasteSystem {
    let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Whether macOS lets this launcher read other apps and post keys; it
    /// isn't asked.
    static var accessibility: Bool { AXIsProcessTrusted() }

    var changeCount: Int { pasteboard.changeCount }

    /// Everything on it, by item and type; nil if that is more than
    /// `maxBytes`, it holds files that would be made only when asked for, or
    /// it changes as it is read.
    func readItems(maxBytes: Int) -> PasteboardItems? {
        let count = pasteboard.changeCount
        var total = 0
        var items: PasteboardItems = []
        for item in pasteboard.pasteboardItems ?? [] {
            var entries: [PasteboardEntry] = []
            for type in item.types {
                if type.rawValue.contains("promised-file") { return nil }
                guard let data = item.data(forType: type) else { continue }
                total += data.count
                if total > maxBytes { return nil }
                entries.append(PasteboardEntry(type.rawValue, data))
            }
            items.append(entries)
        }
        return pasteboard.changeCount == count ? items : nil
    }

    func writeItems(_ items: PasteboardItems) -> Int? {
        let written = items.map { entries in
            let item = NSPasteboardItem()
            for entry in entries { item.setData(entry.data, forType: NSPasteboard.PasteboardType(entry.type)) }
            return item
        }
        pasteboard.clearContents()
        if !written.isEmpty && !pasteboard.writeObjects(written) { return nil }
        return pasteboard.changeCount
    }

    func readText() -> String { pasteboard.string(forType: .string) ?? "" }

    var frontmostPid: Int? {
        NSWorkspace.shared.frontmostApplication.map { Int($0.processIdentifier) }
    }

    func activate(_ pid: Int) -> Bool {
        NSRunningApplication(processIdentifier: pid_t(pid))?.activate() ?? false
    }

    /// What is selected in the app's focused field, "" for nothing; nil if
    /// it doesn't say. An app that hangs must not hang the launcher.
    func selectedText(_ pid: Int) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid_t(pid))
        AXUIElementSetMessagingTimeout(app, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = unsafeBitCast(focused, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var text: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &text) == .success,
              let text, CFGetTypeID(text) == CFStringGetTypeID()
        else { return nil }
        return text as? String
    }

    /// Only these keys: nothing the core sends can choose others.
    func post(_ keys: PostedKeys) -> Bool {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return false }
        var code: CGKeyCode
        var flags = CGEventFlags.maskCommand
        switch keys {
        case .commandV: code = Self.key(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        case .commandC: code = Self.key(for: "c") ?? CGKeyCode(kVK_ANSI_C)
        case .left:
            code = CGKeyCode(kVK_LeftArrow)
            flags = []
        case .delete:
            code = CGKeyCode(kVK_Delete)
            flags = []
        case .space:
            code = CGKeyCode(kVK_Space)
            flags = []
        case .tab:
            code = CGKeyCode(kVK_Tab)
            flags = []
        case .return:
            code = CGKeyCode(kVK_Return)
            flags = []
        }
        // Its own state: keys the person still holds (the hotkey's) aren't
        // added.
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    var secureInput: Bool { IsSecureEventInputEnabled() }
    var trusted: Bool { AXIsProcessTrusted() }

    /// The key that types a letter with ⌘ held, in the keyboard layout in
    /// use: "v" isn't in the same place on every one.
    static func key(for letter: Character) -> CGKeyCode? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let wanted = Array(String(letter).utf16)
        return data.withUnsafeBytes { raw -> CGKeyCode? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var dead: UInt32 = 0
                var typed = [UniChar](repeating: 0, count: 4)
                var length = 0
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDown), UInt32((cmdKey >> 8) & 0xFF),
                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &typed)
                if status == noErr && length == 1 && typed[0] == wanted.first { return CGKeyCode(code) }
            }
            return nil
        }
    }
}
#endif
