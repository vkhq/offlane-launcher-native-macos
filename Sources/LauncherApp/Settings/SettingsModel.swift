#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// What the Settings window shows: the core's settings (through its
/// `SettingsDriver`), with whether each hotkey is held as the launcher's
/// word, Open at Login, which is the launcher's own, Accessibility, which
/// Offlane holds and its core says, and what is wrong or was done. The
/// panes' controls call it.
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
    /// Whether Offlane has Accessibility, to paste and read what is
    /// selected for the launcher.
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
    /// Offlane's core says whether it has Accessibility; with `ask`, it
    /// shows macOS's prompt for Offlane or opens its pane in System
    /// Settings (`launcher.accessibility`). The hub sets it to the core's.
    @ObservationIgnored var coreAccessibility: @MainActor (_ ask: Bool) async -> Bool = { _ in false }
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
        readAccessibility()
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
            readAccessibility(ask: true)
        } else {
            driver.requestPermission(name)
        }
    }

    /// Asks the core whether Offlane has Accessibility (and, with `ask`,
    /// for it), and shows what it says.
    func readAccessibility(ask: Bool = false) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            accessibility = await coreAccessibility(ask)
        }
    }

    /// How a permission stands: Accessibility as Offlane's core says it.
    func permissionState(_ row: Contract.PermissionRow) -> Contract.PermissionRowState {
        row.name == .accessibility ? (accessibility ? .granted : .denied) : row.state
    }

    /// Add App…: the core asks the launcher to have one chosen.
    func addExcludedApp() { driver.addExcludedApp() }

    /// Choose…: the core asks the launcher to have the folder chosen.
    func chooseScriptsFolder() { driver.chooseScriptsFolder() }
}

#endif
