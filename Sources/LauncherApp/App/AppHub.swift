#if canImport(AppKit)
import AppKit
import LauncherKit

/// The launcher's parts outside the panel, joined to it and to the core:
/// the hotkeys (`HotkeyBook`, held as the core's settings ask, told back to
/// the core), the menu bar icon and its menu, the Settings window, Open at
/// Login, and the notice a run says while the panel isn't up.
@MainActor
final class AppHub {
    /// Until the core sends the person's own (the reference's default).
    static let defaultHotkey = "Alt+Space"

    let link: CoreLink
    let panel: PanelController
    let panelCore: PanelCore
    let menuBar: MenuBarItem
    let hotkeys: HotkeyBook
    let settings: SettingsDriver
    let settingsModel: SettingsModel
    private(set) lazy var settingsWindow = SettingsWindowController(model: settingsModel)
    /// The settings as the core last sent them.
    private(set) var current: Contract.LauncherSettingsState?
    /// Says a run's note while the panel isn't up (tests set their own).
    var notice: (String) -> Void = { NoticeWindow.shared.show($0) }

    init(
        link: CoreLink, panel: PanelController, panelCore: PanelCore, menuBar: MenuBarItem,
        registrar: HotkeyBook.Registrar = .carbon()
    ) {
        self.link = link
        self.panel = panel
        self.panelCore = panelCore
        self.menuBar = menuBar
        hotkeys = HotkeyBook(registrar: registrar)
        settings = SettingsDriver(core: link.connection)
        settingsModel = SettingsModel(driver: settings)
        wire()
    }

    private func wire() {
        let connection = link.connection
        let panel = panel
        let driver = panelCore.driver

        // The hotkeys: the launcher's shows and hides the panel; an item's
        // runs it without the panel. Which are held goes to the core.
        hotkeys.onPress = { [weak self] target in
            switch target {
            case .launcher: panel.toggle()
            case .item(let id): self?.itemHotkey(id)
            }
        }
        hotkeys.onReport = { [weak self] report in
            Task { try? await connection.hotkeys(report) }
            self?.hotkeysChanged()
        }
        settings.tryHotkey = { [weak self] accelerator in self?.hotkeys.tryLauncher(accelerator) ?? .refused(0) }
        settings.onState = { [weak self] state in self?.take(state) }
        settingsModel.shown = { [weak self] state in self?.hotkeys.shown(state) ?? state }
        settingsModel.onRecording = { [weak self] on in self?.recording(on) }
        panel.views.onRecording = { [weak self] on in self?.recording(on) }
        driver.onNotice = { [weak self] text in self?.notice(text) }
        panel.showAt = { [weak self] in
            self?.current?.showOn == .keyWindow ? FrontApp.frontWindowCentre() : nil
        }
        // Until the core says otherwise, the default hotkey.
        hotkeys.want([.launcher: Self.defaultHotkey])

        // The core: its settings asked for once connected, again on a new
        // connection; its changes taken as they come.
        link.onStatus.append { [weak self] status in
            guard let self else { return }
            let away = self.link.isAway ? self.link.statusLine : nil
            self.menuBar.setAway(away)
            self.settingsModel.setAway(away)
            if case .connected = status { self.settings.load() }
        }
        link.onRefetch.append { [weak self] _ in self?.settings.load() }
        link.onEvent.append { [weak self] name, payload in self?.settings.event(name, payload: payload) }
        let away = link.isAway ? link.statusLine : nil
        menuBar.setAway(away)
        settingsModel.setAway(away)
        if case .connected = link.status { settings.load() }

        // The menu.
        menuBar.askMenu = { try? await connection.menu() }
        menuBar.onCommand = { [weak self] command in self?.menuCommand(command) }
        hotkeysChanged()
    }

    /// New settings from the core: the hotkeys held as they say, the icon
    /// shown as they say, the panel gone if the launcher was turned off.
    private func take(_ state: Contract.LauncherSettingsState) {
        current = state
        hotkeys.apply(state)
        menuBar.setShown(state.enabled && state.showInMenuBar)
        if !state.enabled { panel.hide() }
        settingsModel.refresh()
    }

    private func hotkeysChanged() {
        let hotkey = hotkeys.wanted[.launcher]
        menuBar.setHotkey(hotkey, held: hotkeys.launcherOK)
        settingsModel.refresh()
    }

    /// A hotkey field records: every hotkey stands aside, so the keys
    /// pressed reach it.
    private func recording(_ on: Bool) {
        if on { hotkeys.pause() } else { hotkeys.resume() }
    }

    /// An item's hotkey: it runs as the core says, the panel hidden first
    /// if it was up; a view it opens shows the panel.
    private func itemHotkey(_ itemId: String) {
        let front = FrontApp.current()
        if panel.isShown { panel.hide() }
        panelCore.driver.hotkeyPressed(itemId, frontApp: front)
    }

    func menuCommand(_ command: MenuBarMenu.Command) {
        let connection = link.connection
        switch command {
        case .openLauncher:
            panel.show()
        case .cancelTimer(let itemId):
            panelCore.driver.runWithoutPanel(itemId, action: Contract.ActionId.cancelTimer.rawValue)
        case .pauseClipboard, .resumeClipboard:
            let minutes = command == .pauseClipboard ? MenuBarMenu.pauseMinutes : 0
            Task { [weak self] in
                do {
                    self?.menuBar.take(try await connection.pauseClipboard(minutes: minutes))
                } catch {
                    self?.notice(SettingsText.failure(error))
                }
            }
        case .settings:
            showSettings()
        case .quit:
            NSApp.terminate(nil)
        }
    }

    func showSettings() {
        panel.hide()
        settingsWindow.present()
    }
}
#endif
