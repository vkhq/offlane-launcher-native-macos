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
    /// Open at Login, the launcher's own (told to the core as it changes).
    private(set) var login: LoginItemState
    /// Whether macOS lets the launcher paste and read what is selected.
    private(set) var accessibility: Bool
    /// The launcher's hotkey field is recording.
    private(set) var recording = false
    /// Whether the core can be asked now; what to say if not.
    private(set) var away: String?

    /// A hotkey field began or ended recording.
    @ObservationIgnored var onRecording: (Bool) -> Void = { _ in }
    /// Open at Login changed (told to the core).
    @ObservationIgnored var onLogin: (LoginItemState) -> Void = { _ in }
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

    /// The driver's state again.
    func refresh() {
        state = driver.state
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

    func set(_ patch: Contract.SettingsSetParams) { driver.set(patch) }

    func setHotkey(_ accelerator: String) { driver.setHotkey(accelerator) }

    func recording(_ on: Bool) {
        guard recording != on else { return }
        recording = on
        onRecording(on)
    }

    func setOpenAtLogin(_ on: Bool) {
        let failed = setLogin(on)
        login = loginState()
        onLogin(login)
        if let failed { error = failed }
    }

    func showLoginItems() { openLoginItems() }

    /// A permission's button: Accessibility is asked for here; the others
    /// are the core's, as it sends the Apple Events.
    func request(_ name: Contract.PermissionRowName) {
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

    /// Add App…: the core asks the launcher to have one chosen.
    func addExcludedApp() { driver.addExcludedApp() }

    /// Choose…: the core asks the launcher to have the folder chosen.
    func chooseScriptsFolder() { driver.chooseScriptsFolder() }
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
