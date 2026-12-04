import Foundation

extension FakeScenario {
    /// Settings for fixture mode and the tests, as a person might have them:
    /// the launcher on with ⌥Space, clipboard history kept with one app
    /// left alone, scripts off, a pin and a hidden row, and the core's
    /// permissions. `bindings` are the items' aliases and hotkeys.
    public static func sampleSettings(bindings: [Contract.BindingRow] = []) -> Contract.LauncherSettingsState {
        Contract.LauncherSettingsState(
            hotkeyOk: true,
            bindings: bindings,
            pins: [
                Contract.PinRow(id: "pin:app:/System/Applications/Calendar.app", title: "Calendar", what: .pin),
                Contract.PinRow(id: "hidden:command:system-empty-trash", title: "Empty Trash", what: .hidden),
            ],
            permissions: [
                Contract.PermissionRow(name: .accessibility, state: .granted),
                Contract.PermissionRow(name: .finder, state: .unasked),
                Contract.PermissionRow(name: .systemEvents, state: .denied),
            ],
            scripts: Contract.LauncherSettingsStateScripts(count: 0),
            enabled: true,
            hotkey: "Alt+Space",
            useFinderSelection: true,
            showInMenuBar: true,
            showOn: .cursor,
            notifyRuns: true,
            clipboardHistory: Contract.ClipboardSettings(
                enabled: true, retentionDays: 30,
                excludedApps: [Contract.ExcludedApp(bundleId: "com.apple.keychainaccess", name: "Keychain Access")]),
            returnOnFile: .open,
            saveResults: .folder,
            confirmSeconds: 2,
            justNow: true,
            openAtLogin: .off)
    }

    /// The menu for fixture mode: a timer running, clipboard history kept.
    public static let sampleMenu = Contract.LauncherMenu(
        outputs: [], downloads: [],
        timers: [Contract.LauncherMenuTimers(id: "timer:tea", name: "Tea", ends: "14:05")],
        clipboard: .on, hotkey: "Alt+Space")
}
