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
            screenshots: Contract.LauncherSettingsStateScreenshots(pictures: 0, recordings: 0, waiting: 0, failed: 0),
            fileIndexStatus: Contract.FileIndexStatus(
                state: .off, files: 0, bytes: 0, unreadable: 0, folders: [], asked: false, firstLook: false,
                accessLost: false),
            noMatchChoices: [],
            inputSources: [],
            bluetoothAsleep: Contract.BluetoothSleepStatus(missing: []),
            gaugesAvailable: ["cpu", "memory", "network"],
            lastWindowQuits: Contract.SwitchStatus(missing: []),
            notificationDismissal: Contract.SwitchStatus(missing: []),
            displayBrightness: Contract.BrightnessStatus(),
            speakToTypeStatus: Contract.SpeakToTypeStatus(available: false, key: "Fn", keyLabel: "Fn", missing: []),
            enabled: true,
            hotkey: "Alt+Space",
            useFinderSelection: true,
            showInMenuBar: true,
            showOn: .cursor,
            returnAfter: 0,
            escapeKey: .clearFirst,
            interfaceSize: .default,
            slimStart: false,
            matchStrictness: .default,
            faviconSource: .site,
            noMatchRows: Contract.NoMatchRows(order: [], hidden: []),
            notifyRuns: true,
            clipboardHistory: Contract.ClipboardSettings(
                enabled: true, retentionDays: 30,
                excludedApps: [Contract.ExcludedApp(bundleId: "com.apple.keychainaccess", name: "Keychain Access")],
                tidyLinks: false, clearAfterMinutes: 0, clearOnLock: false, persist: .disk),
            returnOnFile: .open,
            saveResults: .folder,
            confirmSeconds: 2,
            justNow: true,
            screenshotFinder: false,
            fileIndex: false,
            fileIndexFolders: [],
            fileIndexFullDisk: false,
            quitAllKeep: [],
            moveKeys: Contract.MoveKeys(ctrlNP: true, ctrlJK: false),
            decimalSeparator: .system,
            bluetoothOffAsleep: false,
            windowGap: 0,
            screenEdgeGap: 0,
            gridColumns: 6,
            gridRows: 4,
            installFromDiskImages: false,
            menuBarGauges: [],
            systemAlerts: Contract.AlertSettings2(disk: true, battery: true, cpu: true),
            closeLastWindowQuits: false,
            lastWindowKeep: [],
            dismissNotifications: false,
            activityHistory: false,
            externalBrightness: false,
            speakToType: false,
            speakToTypeVocabulary: [],
            speakToTypeHistory: false,
            speakToTypeSounds: true,
            openAtLogin: .off)
    }

    /// The menu for fixture mode: a timer running, clipboard history kept.
    public static let sampleMenu = Contract.LauncherMenu(
        downloads: [],
        timers: [Contract.LauncherMenuTimers(id: "timer:tea", name: "Tea", ends: "14:05")],
        clipboard: .on, hotkey: "Alt+Space")
}
