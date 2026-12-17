#if canImport(AppKit)
import AppKit
import LauncherKit

/// The launcher's parts outside the panel, joined to it and to the core:
/// the screen the core asks things of (`ScreenDriver`: the hotkeys held as
/// it asks, its dialogs, the selection, Open at Login, effects it starts
/// itself), the menu bar icon and its menu, the Settings window, and the
/// notice a run says while the panel isn't up.
@MainActor
final class AppHub: ScreenHost {
    /// Until the core asks for the person's own (the reference's default).
    static let defaultHotkey = "Alt+Space"

    let link: CoreLink
    let panel: PanelController
    let panelCore: PanelCore
    let menuBar: MenuBarItem
    let hotkeys: HotkeyBook
    let screen: ScreenDriver
    let settings: SettingsDriver
    let settingsModel: SettingsModel
    private(set) lazy var settingsWindow = SettingsWindowController(model: settingsModel)
    /// The settings as the core last sent them.
    private(set) var current: Contract.LauncherSettingsState?
    /// The run the core follows, as it last went (no picture of it yet: noted).
    private(set) var followed: Contract.PillView?
    /// The menu bar's gauges, as the core says them.
    let gauges = GaugeItems()
    /// The overlays the core asks the screen for.
    private(set) lazy var overlays = makeOverlays()
    /// The Top-Edge Tray, watched while the core names its zones.
    private(set) lazy var edgeTray = makeEdgeTray()
    /// Says a run's note while the panel isn't up (tests set their own).
    var notice: (String) -> Void = { NoticeWindow.shared.show($0) }
    /// Open at Login, set by the core (tests set their own).
    var setLogin: (Bool) -> String? = { LoginItem.set($0) }
    /// Asks whether to quit Offlane though work would stop: true for Quit
    /// (tests answer for the person).
    var askQuit: @MainActor (QuitOfflane.Question) -> Bool = { AppHub.askToQuit($0) }
    /// Ends this app, once the core says it is quitting (tests note it).
    var quitApp: @MainActor () -> Void = { NSApp.terminate(nil) }

    init(
        link: CoreLink, panel: PanelController, panelCore: PanelCore, menuBar: MenuBarItem,
        registrar: HotkeyBook.Registrar = .carbon()
    ) {
        self.link = link
        self.panel = panel
        self.panelCore = panelCore
        self.menuBar = menuBar
        hotkeys = HotkeyBook(registrar: registrar)
        screen = ScreenDriver(core: link.connection, hotkeys: hotkeys, panel: panelCore.driver)
        settings = SettingsDriver(core: link.connection)
        settingsModel = SettingsModel(driver: settings)
        wire()
    }

    private func wire() {
        let connection = link.connection
        let panel = panel
        let driver = panelCore.driver
        let screen = screen

        // The screen: the launcher's hotkey shows and hides the panel; an
        // item's is the core's (told, it runs the item and asks for the
        // effects). What only the screen knows is told as it changes.
        screen.host = self
        screen.onLauncherHotkey = {
            panel.toggle()
            BundleGates.shared.nudge()
        }
        screen.onDetached = { [weak self] in
            // Nothing would keep them up to date.
            self?.overlays.hideAll()
            self?.gauges.clear()
            NSLog("Offlane Launcher: another launcher is Offlane's screen now")
        }
        screen.onError = { error in NSLog("Offlane Launcher: \(error)") }
        hotkeys.onChange = { [weak self] in self?.hotkeysChanged() }
        panelCore.report = { change in screen.report(change) }
        settings.effects = { effects in await driver.carryOutForCore(effects) }
        settings.onState = { [weak self] state in self?.take(state) }
        settings.onReset = { driver.forgetResting() }
        settingsModel.onRecording = { [weak self] on in self?.recording(on) }
        settingsModel.onLogin = { state in screen.report(Contract.LauncherScreenContext(openAtLogin: Self.login(state))) }
        // Accessibility is Offlane's: its core says whether it has it and,
        // asked, shows macOS's prompt for Offlane or opens the pane; then
        // the core is told whether the panel can paste.
        let access = CoreAccess(connection)
        settingsModel.coreAccessibility = { [weak self] ask in
            let trusted = await access.trusted(ask: ask)
            if ask { self?.panelCore.tellAccessibility() }
            return trusted
        }
        panel.views.onRecording = { [weak self] on in self?.recording(on) }
        driver.onNotice = { [weak self] text in self?.notice(text) }
        // Beside the menu bar icon for a while, as the reference's tray
        // does; in a notice where the icon isn't shown.
        panelCore.effects.onMenuBarNote = { [weak self] text in
            guard let self else { return }
            if self.menuBar.statusItem.isVisible { self.menuBar.say(text) } else { self.notice(text) }
        }
        panel.showOn = { [weak self] in self?.current?.showOn.rawValue ?? "cursor" }
        panel.frontWindow = { FrontApp.frontWindowFrame() }
        // The walkthrough's own controls: its hotkey is set as Settings'
        // is, and Accessibility asked for as there.
        let walk = panel.state.walk
        walk.onHotkey = { [weak self] accelerator in
            self?.panel.state.walk.problem = nil
            self?.walkSetHotkey = true
            self?.settingsModel.setHotkey(accelerator)
        }
        walk.onAllow = { [weak self] in self?.settingsModel.request(.accessibility) }
        walk.onRecording = { [weak self] on in self?.recording(on) }
        // Apps' icons, from the core.
        for store in [IconStore.shared, IconStore.overlays] {
            store.fetch = { keys in
                try await connection.call(Contract.Methods.Icons.self, Contract.IconsParams(keys: keys))
            }
        }
        // Until the core says otherwise, the default hotkey.
        hotkeys.want([.launcher: Self.defaultHotkey])

        // The core: its settings asked for once connected, again on a new
        // connection, with what the screen knows told again; its changes
        // taken as they come.
        link.onStatus.append { [weak self] status in
            guard let self else { return }
            let away = self.link.isAway ? self.link.statusLine : nil
            self.menuBar.setAway(away)
            self.settingsModel.setAway(away)
            if self.link.isAway {
                self.overlays.hideAll()
                self.gauges.clear()
                self.edgeTray.attach(nil)
            }
            if case .connected = status {
                self.settings.load()
                self.askGauges()
                self.screen.reattached()
                self.edgeTray.attach(self.link.connection)
            }
        }
        link.onRefetch.append { [weak self] _ in self?.settings.load() }
        link.onEvent.append { [weak self] topic, data in
            // Offlane is quitting: the launcher goes with it (the core
            // stops after saying so).
            if topic == "core:quitting" {
                self?.quitApp()
                return
            }
            guard let self, !self.screen.event(topic, data: data), !self.edgeTray.event(topic, data: data) else { return }
            if topic == "launcher:menu", let state = try? data.decode(Contract.LauncherMenuState.self) {
                self.menuBar.take(state)
                return
            }
            if topic == "launcher:gauges" {
                if let lines = try? data.decode([Contract.GaugeLine].self) { self.gauges.sync(lines) }
                return
            }
            self.settings.event(topic, data: data)
        }
        let away = link.isAway ? link.statusLine : nil
        menuBar.setAway(away)
        settingsModel.setAway(away)
        if case .connected = link.status {
            settings.load()
            askGauges()
            edgeTray.attach(link.connection)
        }
        // The displays changed: the tray's zones asked for again.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.edgeTray.askZones() }
            }
        }
        screen.report(Contract.LauncherScreenContext(openAtLogin: Self.login(LoginItem.state)))

        // The menu.
        let hotkeys = hotkeys
        menuBar.askMenu = {
            let hotkey = await MainActor.run { hotkeys.wanted[.launcher] }
            return try? await connection.call(Contract.Methods.Menu.self, Contract.MenuParams(hotkey: hotkey))
        }
        menuBar.onCommand = { [weak self] command in self?.menuCommand(command) }
        menuBar.onOpen = { BundleGates.shared.nudge() }
        gauges.onCommand = { [weak self] command in self?.menuCommand(command) }
        gauges.askMenu = { id in
            try? await connection.call(
                Contract.Methods.GaugeMenu.self, Contract.GaugeMenuParams(id: Contract.LauncherSettingsStateGaugesAvailable(rawValue: id)))
        }
        hotkeysChanged()
    }

    /// Open at Login as the core's word for it.
    static func login(_ state: LoginItemState) -> Contract.LauncherSettingsStateOpenAtLogin? {
        switch state {
        case .on: .on
        case .off: .off
        case .needsApproval: .needsApproval
        case .unavailable: nil
        }
    }

    /// New settings from the core: the icon shown as they say, the panel
    /// gone if the launcher was turned off. (The hotkeys are the core's to
    /// ask for, on `launcher:screen`.)
    private func take(_ state: Contract.LauncherSettingsState) {
        current = state
        panelCore.driver.take(settings: state)
        if walkSetHotkey {
            // The walkthrough's hotkey was taken or not: said on its page,
            // and the step asked for again (it shows the hotkey kept).
            walkSetHotkey = false
            panel.state.walk.problem = state.rejected.map { WalkRules.refused($0, stillWorks: state.hotkey) }
            panelCore.driver.walkRefresh()
        }
        let shown = state.enabled && state.showInMenuBar
        menuBar.setShown(shown)
        if shown != screen.told.menuBar { screen.report(Contract.LauncherScreenContext(menuBar: shown)) }
        if !state.enabled { panel.hide() }
        settingsModel.refresh()
    }

    /// The gauges as they are now; each change after comes on their topic.
    private func askGauges() {
        let connection = link.connection
        Task { [weak self] in
            do {
                let lines = try await connection.call(Contract.Methods.Gauges.self, Contract.Nothing())
                self?.gauges.sync(lines)
            } catch {
                NSLog("Offlane Launcher: the gauges couldn't be asked for: \(error)")
            }
        }
    }

    /// The walkthrough's page set a hotkey: the next settings say whether
    /// it was taken.
    private var walkSetHotkey = false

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

    func menuCommand(_ command: MenuBarMenu.Command) {
        let connection = link.connection
        switch command {
        case .openLauncher:
            panel.show()
        case .cancelTimer(let id):
            call { _ = try await connection.call(Contract.Methods.CancelTimer.self, Contract.CancelTimerParams(id: id)) }
        case .pauseClipboard:
            call { _ = try await connection.call(Contract.Methods.PauseClipboard.self, Contract.Nothing()) }
        case .resumeClipboard:
            call { _ = try await connection.call(Contract.Methods.ResumeClipboard.self, Contract.Nothing()) }
        case .unmuteMics:
            call { _ = try await connection.call(Contract.Methods.DeepLink.self, Contract.DeepLinkParams(url: MenuBarMenu.unmuteMicsLink)) }
        case .stopAwake:
            call { _ = try await connection.call(Contract.Methods.DeepLink.self, Contract.DeepLinkParams(url: MenuBarMenu.stopAwakeLink)) }
        case .testConnection:
            call { _ = try await connection.call(Contract.Methods.TestConnection.self, Contract.Nothing()) }
        case .activityBoard:
            // The board is a window of Offlane's own: Offlane comes forward,
            // as a page of its window does (the core has no link to it).
            if !OfflaneApp.open() { notice("Couldn’t find Offlane") }
        case .workSession(let session):
            call { _ = try await connection.call(Contract.Methods.DeepLink.self, Contract.DeepLinkParams(url: WorkSession.link(session))) }
        case .endWorkSession(let early):
            endWorkSession(early: early)
        case .settings:
            showSettings()
        case .quit:
            NSApp.terminate(nil)
        case .quitOfflane:
            quitOfflane()
        }
    }

    /// Quit Offlane: the core is asked to stop; if work would stop with
    /// it, the person is asked first, and only Quit forces it. The app
    /// itself goes when the core says `core:quitting`.
    private func quitOfflane() {
        let connection = link.connection
        call { [weak self] in
            _ = try await QuitOfflane.quit(connection) { question in self?.askQuit(question) ?? false }
        }
    }

    /// The question as an alert: Cancel the default (↵, and Esc), Quit the
    /// other button. Its icon is the app's unless one is given (the
    /// snapshot's, which stays the same from run to run).
    static func quitAlert(_ question: QuitOfflane.Question, icon: NSImage? = nil) -> NSAlert {
        let alert = NSAlert()
        if let icon { alert.icon = icon }
        alert.alertStyle = .warning
        alert.messageText = question.message
        alert.informativeText = question.detail
        let cancel = alert.addButton(withTitle: question.buttons[0])
        cancel.keyEquivalent = "\r"
        let quit = alert.addButton(withTitle: question.buttons[1])
        quit.keyEquivalent = ""
        quit.hasDestructiveAction = true
        return alert
    }

    static func askToQuit(_ question: QuitOfflane.Question) -> Bool {
        let alert = quitAlert(question)
        NSApp.activate()
        // Esc cancels too: ↵ is Cancel's, so the alert gives Esc to none.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            NSApp.stopModal(withCode: .alertFirstButtonReturn)
            return nil
        }
        let answer = alert.runModal()
        if let escape { NSEvent.removeMonitor(escape) }
        return answer == .alertSecondButtonReturn
    }

    /// Ends the work session from the menu bar: with work left, once the
    /// person has said so (Keep Working is what ↵ and Esc press), and then
    /// again if the core still has it running, as it asks to be asked twice.
    private func endWorkSession(early: Bool) {
        let connection = link.connection
        let end: @MainActor () async throws -> Void = {
            _ = try await connection.call(Contract.Methods.DeepLink.self, Contract.DeepLinkParams(url: WorkSession.endLink))
        }
        guard early else { return call(end) }
        // Ended meanwhile: nothing left to ask about.
        guard let session = WorkSession.line(menuBar.listed?.workSession) else { return }
        let question = WorkSession.endEarlyQuestion(session)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = question.message
        alert.informativeText = question.detail
        let endButton = alert.addButton(withTitle: question.buttons[0])
        let keep = alert.addButton(withTitle: question.buttons[1])
        endButton.keyEquivalent = ""
        keep.keyEquivalent = "\r"
        NSApp.activate()
        // Esc keeps working too.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
            return nil
        }
        let answer = alert.runModal()
        if let escape { NSEvent.removeMonitor(escape) }
        guard answer == .alertFirstButtonReturn else { return }
        let hotkey = hotkeys.wanted[.launcher]
        call {
            try await end()
            // Asked afresh rather than from the menu last told: a session
            // that ended meanwhile isn't ended twice.
            let now = try await connection.call(Contract.Methods.Menu.self, Contract.MenuParams(hotkey: hotkey))
            if WorkSession.line(now.workSession) != nil { try await end() }
        }
    }

    /// A call from the menu: the menu changes as `launcher:menu` says;
    /// what went wrong is said.
    private func call(_ work: @escaping @MainActor () async throws -> Void) {
        Task { [weak self] in
            do {
                try await work()
            } catch {
                self?.notice(SettingsText.failure(error))
            }
        }
    }

    func showSettings() {
        panel.hide()
        settingsWindow.present()
    }

    // MARK: ScreenHost

    func turnOn() {}

    func turnOff() {
        panel.hide()
        overlays.hideAll()
    }

    /// On the Settings window when it is in front (Add App…, Choose…),
    /// else on the panel, or on its own.
    func choose(_ choice: Contract.LauncherChoice) async -> ScreenDriver.Choice {
        if settingsWindow.takesDialogs { return await settingsWindow.choose(choice) }
        return await panelCore.effects.choose(choice)
    }

    func selectedText() async -> String? {
        await panelCore.effects.selectedText()
    }

    /// The core asks for Accessibility for Offlane: asked of it as
    /// Settings' button does.
    func askAccessibility() { settingsModel.readAccessibility(ask: true) }

    func setOpenAtLogin(_ on: Bool) {
        if let failed = setLogin(on) { NSLog("Offlane Launcher: Open at Login: \(failed)") }
        screen.report(Contract.LauncherScreenContext(openAtLogin: Self.login(LoginItem.state)))
        settingsModel.reload()
    }

    func follow(_ pill: Contract.PillView?) {
        followed = pill
    }

    func showOverlay(_ overlay: Contract.OverlayView) {
        if !overlays.show(overlay) { NSLog("Offlane Launcher: an overlay that isn't one was asked for") }
    }

    func hideOverlay(_ id: String) { overlays.hide(id) }

    /// The Top-Edge Tray: its window made once, when first opened; what is
    /// done on it told to the core; the effects the core answers with
    /// carried out as a run's.
    private func makeEdgeTray() -> EdgeTray {
        let driver = panelCore.driver
        let effects = panelCore.effects
        weak var made: EdgeTray?
        weak var window: EdgeTrayPanel?
        effects.trayDrag = { window?.dragOrigin }
        effects.trayDragEnded = { window?.dragEnded() }
        let tray = EdgeTray(EdgeTray.Deps(
            pointer: { OverlayScreen.pointer },
            buttons: { NSEvent.pressedMouseButtons },
            dragCount: { NSPasteboard(name: .drag).changeCount },
            make: {
                let panel = EdgeTrayPanel()
                let model = panel.model
                model.onDrop = { made?.dropped($0) }
                model.onAct = { action, ids in made?.act(action, ids: ids) }
                model.onRemove = { made?.remove($0) }
                model.onClear = { made?.clear() }
                model.onHide = { made?.close() }
                window = panel
                return panel
            },
            later: { ms, run in
                let timer = Timer.scheduledTimer(withTimeInterval: ms / 1000, repeats: false) { _ in
                    MainActor.assumeIsolated { run() }
                }
                return { timer.invalidate() }
            },
            now: { ProcessInfo.processInfo.systemUptime * 1000 },
            carryOut: { effects in _ = await driver.carryOutForCore(effects) },
            note: { [weak self] text in self?.notice(text) }))
        made = tray
        // Looked at as the pointer moves or a button goes down or up,
        // anywhere (another app's window: the global monitor; the
        // launcher's own: the local one), and not on a clock while
        // nothing moves. Mouse events need no permission to be watched.
        tray.wokenByEvents = true
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
        trayMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: kinds) { _ in
                MainActor.assumeIsolated { made?.pointerEvent() }
            },
            NSEvent.addLocalMonitorForEvents(matching: kinds) { event in
                MainActor.assumeIsolated { made?.pointerEvent() }
                return event
            },
        ].compactMap { $0 }
        return tray
    }

    /// The edge tray's event monitors, kept while the hub is.
    private var trayMonitors: [Any] = []

    /// Overlays in windows of their own; what is done on them told to the
    /// core, which decides what it means.
    private func makeOverlays() -> Overlays {
        let connection = link.connection
        let tell: (@escaping () async throws -> Void) -> Void = { work in
            Task {
                do { try await work() } catch { NSLog("Offlane Launcher: an overlay's press: \(error)") }
            }
        }
        weak var made: Overlays?
        let overlays = Overlays(Overlays.Deps(
            make: { kind, lostKeys in
                let window = OverlayPanel(kind: kind, lostKeys: lostKeys)
                window.onPress = { [weak window] itemId in
                    guard let window else { return }
                    made?.pressed(in: window, itemId: itemId)
                }
                window.onInput = { [weak window] input in
                    guard let window else { return }
                    made?.input(in: window, input)
                }
                return window
            },
            pointer: { OverlayScreen.pointer },
            workArea: { OverlayScreen.workArea($0) },
            displays: { OverlayScreen.displays },
            pressed: { id, itemId in
                tell { _ = try await connection.call(Contract.Methods.OverlayPressed.self, Contract.OverlayPressedParams(id: id, itemId: itemId)) }
            },
            input: { id, input in
                tell { _ = try await connection.call(Contract.Methods.OverlayInput.self, Contract.OverlayInputParams(id: id, input: input)) }
            }))
        made = overlays
        return overlays
    }
}
#endif
