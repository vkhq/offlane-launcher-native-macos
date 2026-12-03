#if canImport(AppKit)
import Carbon.HIToolbox
import LauncherKit
import XCTest

@testable import LauncherApp

/// Carbon hotkeys: registering, a press reaching its handler, and a
/// combination another process holds coming back as taken.
@MainActor
final class HotkeySpikeTests: XCTestCase {
    /// Nothing else on a Mac uses these, so the tests own them: one each,
    /// as tests run in parallel processes and one holds its key from another.
    let rare = HotkeyCombo(accelerator: "Command+Control+Alt+Shift+F19")!
    let twice = HotkeyCombo(accelerator: "Command+Control+Alt+Shift+F18")!
    let held = HotkeyCombo(accelerator: "Command+Control+Alt+Shift+F17")!

    func testRegistersAndAPressReachesTheHandler() throws {
        var presses = 0
        guard case .registered(let handle) = Hotkeys.shared.register(rare, onPress: { presses += 1 }) else {
            return XCTFail("could not register ⌃⌥⇧⌘F19")
        }
        defer { Hotkeys.shared.unregister(handle) }

        XCTAssertEqual(Self.press(Hotkeys.signature, handle.id), noErr)
        XCTAssertEqual(presses, 1)
        // Another app's signature, or a hotkey let go of, runs nothing.
        _ = Self.press(0x5465_7374, handle.id)
        Hotkeys.shared.unregister(handle)
        _ = Self.press(Hotkeys.signature, handle.id)
        XCTAssertEqual(presses, 1)
    }

    /// Sends what Carbon sends when a hotkey's keys are pressed.
    static func press(_ signature: OSType, _ id: UInt32) -> OSStatus {
        var event: EventRef?
        let made = CreateEvent(
            nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0,
            EventAttributes(kEventAttributeNone), &event)
        guard made == noErr, let event else { return made }
        defer { ReleaseEvent(event) }
        var hotKeyID = EventHotKeyID(signature: signature, id: id)
        SetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &hotKeyID)
        return SendEventToEventTarget(event, GetApplicationEventTarget())
    }

    /// The default hotkey on this Mac, for the record: free on a runner.
    func testDefaultHotkey() throws {
        let combo = try XCTUnwrap(HotkeyCombo(accelerator: "Alt+Space"))
        let outcome = Hotkeys.shared.register(combo) {}
        SpikeLog.note("spike hotkey: ⌥Space → \(outcome)")
        switch outcome {
        case .registered(let handle): Hotkeys.shared.unregister(handle)
        case .taken: break
        case .refused(let status): XCTFail("⌥Space refused: \(status)")
        }
    }

    /// Registering the same combination twice in this app.
    func testSameAppTwice() throws {
        let first = Hotkeys.shared.register(twice) {}
        let second = Hotkeys.shared.register(twice) {}
        SpikeLog.note("spike hotkey: same app twice → \(first), then \(second)")
        for outcome in [first, second] {
            if case .registered(let handle) = outcome { Hotkeys.shared.unregister(handle) }
        }
        guard case .registered = first else { return XCTFail("first registration: \(first)") }
        XCTAssertEqual(second, .taken)
    }

    /// Another process holds the combination: this one is told it's taken,
    /// and gets it once the other lets go.
    func testHeldByAnotherAppIsTaken() throws {
        let holder = try ChildProcess.compileSwift(Self.holderSource, name: "hotkey-holder")
        let child = try ChildProcess(holder.path, [String(held.keyCode), String(held.modifiers)])
        let status = try child.line()
        XCTAssertEqual(status, "0", "the other process registered it")

        let outcome = Hotkeys.shared.register(held) {}
        SpikeLog.note("spike hotkey: held by another process → \(outcome)")
        if case .registered(let handle) = outcome { Hotkeys.shared.unregister(handle) }
        XCTAssertEqual(outcome, .taken)

        child.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let after = Hotkeys.shared.register(held) {}
        if case .registered(let handle) = after { Hotkeys.shared.unregister(handle) } else {
            XCTFail("once the other let go: \(after)")
        }
    }

    /// Registers a hotkey exclusively, prints the status, and holds it until
    /// its input closes.
    static let holderSource = """
        import Carbon.HIToolbox
        import Foundation
        let args = CommandLine.arguments
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(args[1])!, UInt32(args[2])!, EventHotKeyID(signature: 0x5465_7374, id: 1),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        print(status)
        fflush(stdout)
        _ = readLine()
        """
}
#endif
