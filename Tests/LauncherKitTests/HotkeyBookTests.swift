import Foundation
import Testing

@testable import LauncherKit

/// The hotkeys the launcher holds, against a registrar that plays macOS:
/// it gives each combination once, and keeps some as another app's.
@MainActor
@Suite struct HotkeyBookTests {
    /// macOS as far as hotkeys go.
    @MainActor
    final class FakeMac {
        var held: [Int: HotkeyCombo] = [:]
        var presses: [Int: @MainActor () -> Void] = [:]
        var othersHold: Set<HotkeyCombo> = []
        var next = 1
        var registrations: [HotkeyCombo] = []

        var registrar: HotkeyBook.Registrar {
            HotkeyBook.Registrar(
                register: { [unowned self] combo, press in
                    registrations.append(combo)
                    if othersHold.contains(combo) || held.values.contains(combo) { return (.taken, nil) }
                    let token = next
                    next += 1
                    held[token] = combo
                    presses[token] = press
                    return (.held, token)
                },
                unregister: { [unowned self] token in
                    held[token] = nil
                    presses[token] = nil
                })
        }

        func press(_ accelerator: String) {
            let combo = HotkeyCombo(accelerator: accelerator)!
            for (token, held) in held where held == combo { presses[token]?() }
        }

        var holding: Set<String> {
            Set(held.values.map { combo in
                ["Alt+Space", "Control+Alt+Space", "Control+Alt+T", "Control+Alt+G", "Command+Shift+F"]
                    .first { HotkeyCombo(accelerator: $0) == combo } ?? "?"
            })
        }
    }

    static func settings(
        hotkey: String = "Alt+Space", enabled: Bool = true, bindings: [Contract.BindingRow] = []
    ) -> Contract.LauncherSettingsState {
        var settings = FakeScenario.sampleSettings(bindings: bindings)
        settings.hotkey = hotkey
        settings.enabled = enabled
        return settings
    }

    static let textEdit = Contract.BindingRow(itemId: "app:te", title: "TextEdit", alias: "te", hotkey: "Control+Alt+T")
    static let aliasOnly = Contract.BindingRow(itemId: "app:cal", title: "Calendar", alias: "cal")

    @Test func holdsTheLauncherAndItemHotkeysAndSaysSo() {
        let mac = FakeMac()
        let book = HotkeyBook(registrar: mac.registrar)
        var pressed: [HotkeyBook.Target] = []
        var reports: [LauncherAnswers.HotkeysParams] = []
        book.onPress = { pressed.append($0) }
        book.onReport = { reports.append($0) }
        book.apply(Self.settings(bindings: [Self.textEdit, Self.aliasOnly]))
        #expect(mac.holding == ["Alt+Space", "Control+Alt+T"])
        // The launcher's first.
        #expect(mac.registrations.first == HotkeyCombo(accelerator: "Alt+Space"))
        mac.press("Control+Alt+T")
        mac.press("Alt+Space")
        #expect(pressed == [.item("app:te"), .launcher])
        #expect(reports.last == .init(launcher: true, items: [.init(itemId: "app:te", ok: true)]))
    }

    /// Another app holds the launcher's hotkey: said as not held, to the
    /// core and in the settings shown; the item's is still held.
    @Test func aHotkeyAnotherAppHoldsIsSaidToBeTaken() {
        let mac = FakeMac()
        mac.othersHold = [HotkeyCombo(accelerator: "Alt+Space")!]
        let book = HotkeyBook(registrar: mac.registrar)
        var reports: [LauncherAnswers.HotkeysParams] = []
        book.onReport = { reports.append($0) }
        let settings = Self.settings(bindings: [Self.textEdit])
        book.apply(settings)
        #expect(book.outcomes[.launcher] == .taken)
        #expect(!book.launcherOK)
        #expect(mac.holding == ["Control+Alt+T"])
        #expect(reports.last == .init(launcher: false, items: [.init(itemId: "app:te", ok: true)]))
        let shown = book.shown(settings)
        #expect(!shown.hotkeyOk)
        #expect(shown.bindings.first?.hotkeyOk == true)
    }

    /// An item's hotkey the same as the launcher's: the launcher keeps it.
    @Test func theLaunchersHotkeyWinsAClash() {
        let mac = FakeMac()
        let book = HotkeyBook(registrar: mac.registrar)
        let clash = Contract.BindingRow(itemId: "app:a", title: "A", hotkey: "Alt+Space")
        book.apply(Self.settings(bindings: [clash]))
        #expect(book.outcomes[.launcher] == .held)
        #expect(book.outcomes[.item("app:a")] == .taken)
        #expect(book.shown(Self.settings(bindings: [clash])).bindings.first?.hotkeyOk == false)
    }

    @Test func changesLetGoOfWhatIsNoLongerAskedFor() {
        let mac = FakeMac()
        let book = HotkeyBook(registrar: mac.registrar)
        book.apply(Self.settings(bindings: [Self.textEdit]))
        let before = mac.registrations.count
        // The same settings again: nothing is registered again.
        book.apply(Self.settings(bindings: [Self.textEdit]))
        #expect(mac.registrations.count == before)
        // The item's hotkey changed, the launcher's didn't.
        var moved = Self.textEdit
        moved.hotkey = "Control+Alt+G"
        book.apply(Self.settings(bindings: [moved]))
        #expect(mac.holding == ["Alt+Space", "Control+Alt+G"])
        #expect(mac.registrations.count == before + 1)
        // Its binding deleted.
        book.apply(Self.settings())
        #expect(mac.holding == ["Alt+Space"])
        // The launcher turned off: none.
        book.apply(Self.settings(enabled: false, bindings: [moved]))
        #expect(mac.holding.isEmpty)
        #expect(book.launcherOK)
        #expect(book.report == .init(launcher: true, items: []))
    }

    /// While a hotkey field records, the keys pressed reach it: nothing is
    /// held, and what changes meanwhile is held when it is done.
    @Test func recordingLetsGoOfEveryHotkeyUntilItIsDone() {
        let mac = FakeMac()
        let book = HotkeyBook(registrar: mac.registrar)
        book.apply(Self.settings(bindings: [Self.textEdit]))
        book.pause()
        #expect(mac.holding.isEmpty)
        #expect(book.isPaused)
        // Still said to be held: it is only for a moment.
        #expect(book.report.launcher)
        book.apply(Self.settings(bindings: [Self.textEdit, Contract.BindingRow(itemId: "app:f", title: "F", hotkey: "Command+Shift+F")]))
        #expect(mac.holding.isEmpty)
        book.resume()
        #expect(mac.holding == ["Alt+Space", "Control+Alt+T", "Command+Shift+F"])
    }

    /// A new hotkey for the launcher is tried before it is saved: if
    /// macOS gives it, it takes the old one's place; if not, the old one
    /// stays.
    @Test func aNewLauncherHotkeyIsTriedFirst() {
        let mac = FakeMac()
        mac.othersHold = [HotkeyCombo(accelerator: "Command+Shift+F")!]
        let book = HotkeyBook(registrar: mac.registrar)
        var pressed: [HotkeyBook.Target] = []
        book.onPress = { pressed.append($0) }
        book.apply(Self.settings())
        book.pause()
        #expect(book.tryLauncher("Command+Shift+F") == .taken)
        #expect(!book.isPaused)
        #expect(mac.holding == ["Alt+Space"])
        #expect(book.tryLauncher("Control+Alt+Space") == .held)
        #expect(mac.holding == ["Control+Alt+Space"])
        mac.press("Control+Alt+Space")
        #expect(pressed == [.launcher])
        // The core's answer then names it: nothing more to do.
        let count = mac.registrations.count
        book.apply(Self.settings(hotkey: "Control+Alt+Space"))
        #expect(mac.registrations.count == count)
        #expect(book.tryLauncher("Nonsense+Key") == .unreadable)
    }
}
