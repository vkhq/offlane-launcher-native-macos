#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// What the Settings window shows: the core's settings (through its
/// `SettingsDriver`), with whether each hotkey is held as the launcher's
/// word, Open at Login and Accessibility, which are the launcher's own,
/// and what is wrong or was done. The panes' controls call it.
@MainActor
@Observable
final class SettingsModel {
    @ObservationIgnored let driver: SettingsDriver
    /// The settings as shown; nil until the core has answered.
    private(set) var state: Contract.LauncherSettingsState?
    private(set) var error: String?
    private(set) var note: String?
    /// Open at Login, the launcher's own.
    private(set) var login: LoginItemState
    /// Whether macOS lets the launcher paste and read what is selected.
    private(set) var accessibility: Bool
    /// The launcher's hotkey field is recording.
    private(set) var recording = false
    /// Whether the core can be asked now; what to say if not.
    private(set) var away: String?

    /// The settings as the person should see them (the hotkeys' outcomes).
    @ObservationIgnored var shown: (Contract.LauncherSettingsState) -> Contract.LauncherSettingsState = { $0 }
    /// A hotkey field began or ended recording.
    @ObservationIgnored var onRecording: (Bool) -> Void = { _ in }
    /// Has the person choose an app or a folder: its path, or nil.
    @ObservationIgnored var chooseApp: () async -> String? = { nil }
    @ObservationIgnored var chooseFolder: () async -> String? = { nil }
    /// The launcher's own, from macOS (tests set their own).
    @ObservationIgnored var loginState: () -> LoginItemState = { LoginItem.state }
    @ObservationIgnored var setLogin: (Bool) -> String? = { LoginItem.set($0) }
    @ObservationIgnored var openLoginItems: () -> Void = { LoginItem.openSettings() }
    @ObservationIgnored var readAccessibility: () -> Bool = { MacPasteSystem.accessibility }
    @ObservationIgnored var askAccessibility: () -> Void = { AccessibilityAsk.ask() }
    @ObservationIgnored var openOfflane: () -> Void = { _ = OfflaneApp.open() }

    init(driver: SettingsDriver) {
        self.driver = driver
        login = .unavailable
        accessibility = false
        driver.onChange = { [weak self] in self?.refresh() }
    }

    /// The driver's state again, through `shown`.
    func refresh() {
        state = driver.state.map(shown)
        error = driver.error
        note = driver.note
    }

    /// The window came to the front: everything is read again (Login Items
    /// and Accessibility may have changed in System Settings).
    func reload() {
        login = loginState()
        accessibility = readAccessibility()
        driver.load()
    }

    func setAway(_ text: String?) {
        away = text
    }

    func set(_ patch: Contract.LauncherSettingsPatch) { driver.set(patch) }

    func setHotkey(_ accelerator: String) { driver.setHotkey(accelerator) }

    func recording(_ on: Bool) {
        guard recording != on else { return }
        recording = on
        onRecording(on)
    }

    func setOpenAtLogin(_ on: Bool) {
        let failed = setLogin(on)
        login = loginState()
        if let failed { error = failed }
    }

    func showLoginItems() { openLoginItems() }

    /// A permission's button: Accessibility is asked for here; the others
    /// are the core's, as it sends the Apple Events.
    func request(_ name: Contract.Permission) {
        if name == .accessibility {
            askAccessibility()
            accessibility = readAccessibility()
        } else {
            driver.requestPermission(name)
        }
    }

    /// How a permission stands: Accessibility as macOS says it of this app.
    func permissionState(_ row: Contract.PermissionRow) -> Contract.PermissionRowState {
        row.name == .accessibility ? (accessibility ? .granted : .denied) : row.state
    }

    func addExcludedApp() {
        Task {
            guard let path = await chooseApp() else { return }
            driver.addExcludedApp(path: path)
        }
    }

    func chooseScriptsFolder() {
        Task {
            guard let path = await chooseFolder() else { return }
            driver.chooseScriptsFolder(path: path)
        }
    }
}

/// Asks macOS for Accessibility: its prompt the first time, then System
/// Settings › Privacy & Security › Accessibility.
@MainActor
enum AccessibilityAsk {
    static func ask() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 sees as shared state.
        let prompt = "AXTrustedCheckOptionPrompt"
        if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
#endif
