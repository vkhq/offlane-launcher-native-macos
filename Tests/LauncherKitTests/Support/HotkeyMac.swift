import Foundation

@testable import LauncherKit

/// macOS as far as hotkeys go.
@MainActor
final class HotkeyMac {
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
