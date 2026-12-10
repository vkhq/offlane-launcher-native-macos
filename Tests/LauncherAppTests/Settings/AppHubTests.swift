#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// macOS as far as hotkeys go: each combination given once, some kept as
/// another app's; presses sent by hand.
@MainActor
final class TestHotkeys {
    var held: [Int: HotkeyCombo] = [:]
    var presses: [Int: @MainActor () -> Void] = [:]
    var othersHold: Set<HotkeyCombo> = []
    private var next = 1

    var registrar: HotkeyBook.Registrar {
        HotkeyBook.Registrar(
            register: { [weak self] combo, press in
                guard let self else { return (.refused(0), nil) }
                if othersHold.contains(combo) || held.values.contains(combo) { return (.taken, nil) }
                let token = next
                next += 1
                held[token] = combo
                presses[token] = press
                return (.held, token)
            },
            unregister: { [weak self] token in
                guard let self else { return }
                held[token] = nil
                presses[token] = nil
            })
    }

    func holds(_ accelerator: String) -> Bool { held.values.contains(HotkeyCombo(accelerator: accelerator)!) }

    func press(_ accelerator: String) {
        let combo = HotkeyCombo(accelerator: accelerator)!
        for (token, held) in held where held == combo { presses[token]?() }
    }
}

/// The hotkeys, the menu and Settings joined to the panel and a fake core
/// over the socket, as the app joins them.
extension PanelCoreTests {
    static let textEdit = Contract.BindingRow(itemId: "app:TextEdit", title: "TextEdit", alias: "te", hotkey: "Control+Alt+T")

    static var hubScenario: FakeScenario {
        FakeScenario(
            name: "hub",
            settings: FakeScenario.sampleSettings(bindings: [textEdit]),
            menu: FakeScenario.sampleMenu,
            hotkeys: ["Control+Alt+T": [.menuBarNote(Contract.EffectMenuBarNote(text: "Opened TextEdit"))]])
    }

    func hub(_ mac: TestHotkeys, notices: @escaping (String) -> Void = { _ in }) -> (AppHub, MenuBarItem) {
        let menuBar = MenuBarItem()
        let hub = AppHub(link: link, panel: controller, panelCore: joined, menuBar: menuBar, registrar: mac.registrar)
        hub.notice = notices
        hub.setLogin = { _ in nil }
        addTeardownBlock { @MainActor in
            NSStatusBar.system.removeStatusItem(menuBar.statusItem)
            hub.settingsWindow.close()
        }
        return (hub, menuBar)
    }

    /// The fake core, and the hub joined to it before it connects (as the
    /// app joins it: the core asks the screen for the hotkeys as it
    /// attaches).
    func startHub(
        _ scenario: FakeScenario, _ mac: TestHotkeys, notices: @escaping (String) -> Void = { _ in }
    ) async throws -> (FakeCore, AppHub, MenuBarItem) {
        let core = try prepare(scenario)
        let (hub, menuBar) = self.hub(mac, notices: notices)
        try await connect()
        return (core, hub, menuBar)
    }

    /// The screen's answers to the core's hotkey requests.
    func hotkeyResults(_ core: FakeCore) async -> [Bool] {
        await requests(core, Contract.Methods.HotkeyResult.name).compactMap { $0.objectValue?["ok"]?.boolValue }
    }

    /// The hotkeys the core asks the screen for are held, each answered,
    /// and its changes are followed.
    func testHotkeysFollowTheCoresRequests() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        try await eventually("the settings' hotkeys held") { mac.holds("Alt+Space") && mac.holds("Control+Alt+T") }
        try await eventually("answered") { await self.hotkeyResults(core) == [true, true] }
        // The launcher's toggles the panel.
        mac.press("Alt+Space")
        XCTAssertTrue(controller.isShown)
        mac.press("Alt+Space")
        try await eventually("hidden") { !self.controller.isShown }
        // The core lets go of the item's.
        await core.ask(.unregisterHotkey(.init(accelerator: "Control+Alt+T")))
        try await eventually("let go of") { !mac.holds("Control+Alt+T") }
        XCTAssertTrue(mac.holds("Alt+Space"))
        // Turned off: none, and no icon.
        hub.settings.set(Contract.SettingsSetParams(enabled: false))
        try await eventually("no icon") { !hub.menuBar.statusItem.isVisible }
        await core.ask(.turnOff(.init()))
        try await eventually("none held") { mac.held.isEmpty }
    }

    /// Another app holds the launcher's hotkey: the menu and Settings say
    /// so, the core is told, and Settings' suggestion takes another.
    func testATakenHotkeyIsSaidAndAnotherOffered() async throws {
        let mac = TestHotkeys()
        mac.othersHold = [HotkeyCombo(accelerator: "Alt+Space")!]
        let (core, hub, menuBar) = try await startHub(Self.hubScenario, mac)
        try await eventually("told to the core") { await self.hotkeyResults(core).first == false }
        try await eventually("said in Settings") { hub.settingsModel.state?.hotkeyOk == false }
        XCTAssertEqual(menuBar.menu.items.first?.title, "⌥Space is in use by another app")
        // Settings' Use ⌃⌥Space: the core asks for it to be held, then saves it.
        hub.settingsModel.setHotkey(SettingsText.fallbackHotkey)
        try await eventually("saved") { await core.settings?.hotkey == SettingsText.fallbackHotkey }
        XCTAssertTrue(mac.holds(SettingsText.fallbackHotkey))
        try await eventually("shown as held") { hub.settingsModel.state?.hotkeyOk == true }
        XCTAssertEqual(menuBar.menu.items.first?.title, "Open Launcher")
        // One another app holds is refused; the one before stays.
        mac.othersHold.insert(HotkeyCombo(accelerator: "Command+Shift+F")!)
        hub.settingsModel.setHotkey("Command+Shift+F")
        try await eventually("refused") {
            hub.settingsModel.error == SettingsText.hotkeyRejected("Command+Shift+F", kept: SettingsText.fallbackHotkey)
        }
        let kept = await core.settings?.hotkey
        XCTAssertEqual(kept, SettingsText.fallbackHotkey)
        XCTAssertTrue(mac.holds(SettingsText.fallbackHotkey))
    }

    /// An item's hotkey is told to the core, which has the screen carry out
    /// its effects with the panel not up.
    func testAnItemsHotkeyIsTheCores() async throws {
        let mac = TestHotkeys()
        var notices: [String] = []
        let (core, _, menuBar) = try await startHub(Self.hubScenario, mac) { notices.append($0) }
        try await eventually("held") { mac.holds("Control+Alt+T") }
        mac.press("Control+Alt+T")
        // Beside the menu bar's icon while it shows; else a notice.
        try await eventually("the note") {
            menuBar.statusItem.button?.attributedTitle.string.contains("Opened TextEdit") == true || notices == ["Opened TextEdit"]
        }
        XCTAssertFalse(controller.isShown)
        let pressed = await requests(core, Contract.Methods.HotkeyPressed.name)
        XCTAssertEqual(pressed, [["accelerator": "Control+Alt+T"]])
        try await eventually("carried out") { await self.requests(core, Contract.Methods.CarriedOut.name).count == 1 }
    }

    /// A snippet pasted from the panel: the core has the panel hidden part
    /// way through the run (`launcher:screen`'s `effects`, before it reads
    /// what is selected) and answers the run only once the screen says it
    /// was carried out. The panel hides at once, and `launcher.carriedOut`
    /// reaches the core while the run is still waiting. The run answers
    /// without hiding, so only the request can have hidden it.
    func testAHideAskedPartWayThroughARunIsCarriedOutAtOnce() async throws {
        let snippet = Item(id: "snippet:greeting", source: "snippet", title: "Greeting", actions: ["paste"])
        var scenario = Self.hubScenario
        scenario.searches = ["gre": .init(sections: [ResultSection(heading: "Snippets", items: [snippet])])]
        scenario.runs = ["snippet:greeting paste": [try JSONValue(encoding: Contract.RunAnswer.done(hide: false))]]
        scenario.during = ["snippet:greeting paste": [.hide(.init())]]
        let (core, _, _) = try await startHub(scenario, TestHotkeys())
        await core.setAnswerWait(.seconds(3))
        controller.show()
        try type("gre")
        try await eventually("the snippet's row") { self.titles == ["Greeting"] }
        let asked = Date()
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("hidden", seconds: 2) { !self.controller.isShown }
        try await eventually("told the core", seconds: 4) { await core.duringAnswers.count == 1 }
        let told = await core.duringAnswers
        XCTAssertEqual(told.first??.objectValue?["ok"], .bool(true), "the core wasn't told in time: \(told)")
        XCTAssertLessThan(Date().timeIntervalSince(asked), 2.5)
        let runs = await requests(core, Contract.Methods.Run.name)
        XCTAssertEqual(runs.first?.objectValue?["action"], "paste")
        XCTAssertFalse(controller.isShown)
    }

    /// While a form's hotkey field records, no hotkey is held, so the keys
    /// pressed reach it.
    func testRecordingLetsGoOfTheHotkeys() async throws {
        let mac = TestHotkeys()
        _ = try await startHub(Self.hubScenario, mac)
        try await eventually("held") { mac.held.count == 2 }
        controller.views.recording = true
        XCTAssertTrue(mac.held.isEmpty)
        controller.views.recording = false
        XCTAssertEqual(mac.held.count, 2)
    }

    /// The menu's entries do what they say, through the core where they
    /// are the core's.
    func testTheMenusCommands() async throws {
        let mac = TestHotkeys()
        let (core, hub, menuBar) = try await startHub(Self.hubScenario, mac)
        menuBar.menuNeedsUpdate(menuBar.menu)
        try await eventually("the core's entries") { menuBar.menu.items.contains { $0.title == "Tea — ends at 14:05" } }
        let asked = await requests(core, Contract.Methods.Menu.name)
        XCTAssertEqual(asked.last?.objectValue?["hotkey"], "Alt+Space")
        hub.menuCommand(.cancelTimer(id: "timer:tea"))
        try await eventually("cancelled") { menuBar.listed?.timers.isEmpty == true }
        XCTAssertFalse(menuBar.menu.items.contains { $0.title.hasPrefix("Tea") })
        hub.menuCommand(.pauseClipboard)
        try await eventually("paused") { menuBar.listed?.clipboard == .paused }
        XCTAssertTrue(menuBar.menu.items.contains { $0.title.hasPrefix("Resume Clipboard History") })
        let cancelled = await requests(core, Contract.Methods.CancelTimer.name)
        XCTAssertEqual(cancelled, [["id": "timer:tea"]])
        hub.menuCommand(.resumeClipboard)
        try await eventually("resumed") { menuBar.listed?.clipboard == .on }
        hub.menuCommand(.openLauncher)
        XCTAssertTrue(controller.isShown)
        hub.menuCommand(.settings)
        XCTAssertFalse(controller.isShown)
        XCTAssertTrue(hub.settingsWindow.window?.isVisible == true)
    }

    /// Quit Offlane with nothing running: the core quits without a
    /// question, says `core:quitting`, and the launcher quits with it.
    func testQuitOfflaneWithNothingRunning() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        var asked: [QuitOfflane.Question] = []
        var quit = 0
        hub.askQuit = { asked.append($0); return false }
        hub.quitApp = { quit += 1 }
        hub.menuCommand(.quitOfflane)
        try await eventually("the launcher quits") { quit == 1 }
        XCTAssertTrue(asked.isEmpty)
        let asks = await core.quitAsks
        XCTAssertEqual(asks, [false])
    }

    /// With work running, the person is asked; Cancel keeps Offlane and
    /// the launcher running, asking the core nothing more.
    func testQuitOfflaneCancelled() async throws {
        let mac = TestHotkeys()
        var scenario = Self.hubScenario
        scenario.work = FakeScenario.Work(jobs: 2, downloads: 1)
        let (core, hub, _) = try await startHub(scenario, mac)
        var asked: [QuitOfflane.Question] = []
        var quit = 0
        hub.askQuit = { asked.append($0); return false }
        hub.quitApp = { quit += 1 }
        hub.menuCommand(.quitOfflane)
        try await eventually("asked") { asked.count == 1 }
        XCTAssertEqual(asked.first?.message, "Quit Offlane?")
        XCTAssertEqual(asked.first?.detail, "2 jobs and 1 download will stop.")
        XCTAssertEqual(asked.first?.buttons, ["Cancel", "Quit"])
        try await Task.sleep(for: .milliseconds(200))
        let asks = await core.quitAsks
        XCTAssertEqual(asks, [false])
        XCTAssertEqual(quit, 0)
        let quitting = await core.quitting
        XCTAssertFalse(quitting)
    }

    /// With work running, Quit asks the core again with `force`; it quits,
    /// and the launcher with it.
    func testQuitOfflaneForced() async throws {
        let mac = TestHotkeys()
        var scenario = Self.hubScenario
        scenario.work = FakeScenario.Work(jobs: 1)
        let (core, hub, _) = try await startHub(scenario, mac)
        var quit = 0
        hub.askQuit = { _ in true }
        hub.quitApp = { quit += 1 }
        hub.menuCommand(.quitOfflane)
        try await eventually("the launcher quits") { quit == 1 }
        let asks = await core.quitAsks
        XCTAssertEqual(asks, [false, true])
    }

    /// Offlane quits some other way (its own window, the Dock): the core
    /// says `core:quitting` and the launcher goes too.
    func testTheCoreQuittingEndsTheLauncher() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        var quit = 0
        hub.quitApp = { quit += 1 }
        // Connected means its topics are followed.
        await core.publish(.coreQuitting([:]))
        try await eventually("the launcher quits") { quit == 1 }
    }

    /// The question as macOS asks it: Cancel the default button, Quit
    /// beside it, marked as the one that stops work.
    func testTheQuitAlert() throws {
        let alert = AppHub.quitAlert(QuitOfflane.question(jobs: 2, downloads: 1))
        XCTAssertEqual(alert.messageText, "Quit Offlane?")
        XCTAssertEqual(alert.informativeText, "2 jobs and 1 download will stop.")
        XCTAssertEqual(alert.buttons.map(\.title), ["Cancel", "Quit"])
        XCTAssertEqual(alert.buttons[0].keyEquivalent, "\r")
        XCTAssertTrue(alert.buttons[1].hasDestructiveAction)
    }

    /// The Settings window: its toolbar of panes, the core's settings in
    /// them, a change sent and followed by the launcher's own parts.
    func testTheSettingsWindow() async throws {
        let mac = TestHotkeys()
        let (core, hub, menuBar) = try await startHub(Self.hubScenario, mac)
        try await eventually("held before") { mac.held.count == 2 }
        hub.showSettings()
        let window = try XCTUnwrap(hub.settingsWindow.window)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.title, "Launcher")
        XCTAssertFalse(hub.settingsModel.recording, "opening Settings doesn't record")
        XCTAssertEqual(hub.settingsWindow.tabs.tabViewItems.map(\.label),
                       ["Launcher", "Aliases & Hotkeys", "Clipboard", "Scripts", "Permissions", "Data"])
        try await eventually("the settings") { hub.settingsModel.state != nil }
        hub.settingsModel.set(Contract.SettingsSetParams(showInMenuBar: false))
        try await eventually("the icon gone") { !menuBar.statusItem.isVisible }
        let shown = await core.settings?.showInMenuBar
        XCTAssertEqual(shown, false)
        // Recording the launcher's hotkey lets go of every hotkey.
        try await eventually("held") { mac.held.count == 2 }
        hub.settingsModel.recording(true)
        XCTAssertTrue(mac.held.isEmpty)
        window.close()
        XCTAssertEqual(mac.held.count, 2, "closing mid-recording gives the hotkeys back")
        // Each pane.
        hub.settingsWindow.present(.permissions)
        XCTAssertEqual(hub.settingsWindow.pane, .permissions)
        XCTAssertEqual(window.title, "Permissions")
    }

    /// No core: the window says so and offers to open Offlane.
    func testTheSettingsWindowWithoutTheCore() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        server?.stop()
        await core.dropAll()
        try await eventually("away") { hub.settingsModel.away != nil }
        XCTAssertTrue(mac.holds("Alt+Space"), "the hotkey stays while the core is away")
    }

    /// The core's dialogs on the screen: Add App… in Settings is asked of
    /// the screen as a choice, the app chosen named back.
    func testTheCoresDialogsAreTheScreens() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        joined.effects.chooser = { _ in [URL(fileURLWithPath: AppEffectsTests.textEdit)] }
        try await eventually("the settings") { hub.settingsModel.state != nil }
        hub.settingsModel.addExcludedApp()
        try await eventually("excluded") {
            await core.settings?.clipboardHistory.excludedApps.map(\.name).contains("TextEdit") == true
        }
        let chosen = await requests(core, Contract.Methods.Chosen.name)
        XCTAssertEqual(chosen.first?.objectValue?["app"], .string(AppEffectsTests.textEdit))
    }

    /// What only the screen knows reaches the core: shown or not, and Open
    /// at Login as the core asks it to be.
    func testTheScreensContextAndOpenAtLogin() async throws {
        let mac = TestHotkeys()
        let (core, hub, _) = try await startHub(Self.hubScenario, mac)
        var set: [Bool] = []
        hub.setLogin = { on in set.append(on); return nil }
        try await eventually("held") { mac.holds("Alt+Space") }
        controller.show()
        try await eventually("visible told") { await core.context.visible == true }
        controller.hide()
        try await eventually("hidden told") { await core.context.visible == false }
        await core.ask(.openAtLogin(.init(on: true)))
        try await eventually("set") { set == [true] }
        try await eventually("reported") { await self.requests(core, Contract.Methods.Context.name).count >= 3 }
    }
}
#endif
