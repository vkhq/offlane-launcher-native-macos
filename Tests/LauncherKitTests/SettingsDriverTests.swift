import Foundation
import Testing

@testable import LauncherKit

/// The Settings window's side of the core, through the fake core: every
/// control's call, the core's answers shown, its events taken, what is
/// wrong said.
@MainActor
@Suite struct SettingsDriverTests {
    /// The settings driver beside the screen, the fake core's own: the
    /// core asks the screen to choose and to hold hotkeys.
    @MainActor
    final class Rig {
        let core: FakeCore
        let session: CoreSession
        let driver: SettingsDriver
        let mac = HotkeyMac()
        let screen: ScreenDriver
        let host = RecordingHost()
        var states: [Contract.LauncherSettingsState] = []
        private var pumping: Task<Void, Never>?

        init(_ scenario: FakeScenario = FakeScenario(name: "settings", settings: FakeScenario.sampleSettings())) async {
            core = FakeCore(scenario: scenario)
            session = CoreSession(channel: await core.connectInMemory())
            await session.start()
            driver = SettingsDriver(core: session)
            screen = ScreenDriver(core: session, hotkeys: HotkeyBook(registrar: mac.registrar), panel: nil)
            driver.onState = { [weak self] in self?.states.append($0) }
            driver.effects = { [host] effects in
                host.did += effects.map { "effect \($0.kind)" }
                return true
            }
            screen.host = host
            let notifications = session.notifications
            let driver = driver
            let screen = screen
            pumping = Task { @MainActor in
                for await notification in notifications {
                    guard case .event(let topic, let data) = CoreNotice(notification) else { continue }
                    if !screen.event(topic, data: data) { driver.event(topic, data: data) }
                }
            }
            _ = try? await session.call(CoreHello.method, CoreHello(version: "test").params)
            _ = try? await session.call("subscribe", ["topics": .array(Contract.Topic.names.map { .string($0) })])
            _ = try? await session.call(Contract.Methods.Attach.self, Contract.Nothing())
        }

        var state: Contract.LauncherSettingsState { driver.state! }

        func methods() async -> [String] { await core.methods }

        func close() async {
            let problems = await core.problems
            #expect(problems.isEmpty, "\(problems)")
            pumping?.cancel()
            await session.close()
        }
    }

    @Test func loadsAndChangesTheSettings() async throws {
        let rig = await Rig()
        rig.driver.load()
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Alt+Space")
        rig.driver.set(Contract.SettingsSetParams(showInMenuBar: false))
        rig.driver.set(Contract.SettingsSetParams(clipboardHistory: .init(retentionDays: 7)))
        rig.driver.set(Contract.SettingsSetParams(confirmSeconds: 5))
        await rig.driver.settled()
        #expect(!rig.state.showInMenuBar)
        #expect(rig.state.clipboardHistory.retentionDays == 7)
        #expect(rig.state.confirmSeconds == 5)
        #expect(rig.states.count >= 4)
        #expect(rig.driver.error == nil)
        let sets = await rig.core.received.compactMap { message -> JSONValue? in
            if case .request(let r) = message, r.method == Contract.Methods.SettingsSet.name { return r.params }
            return nil
        }
        #expect(sets.first == ["showInMenuBar": false])
        await rig.close()
    }

    @Test func eachListsRowIsRemovedThroughTheCore() async throws {
        let rig = await Rig(FakeScenario(name: "settings", settings: FakeScenario.sampleSettings(bindings: [
            Contract.BindingRow(itemId: "app:te", title: "TextEdit", hotkey: "Control+Alt+T"),
        ])))
        rig.driver.load()
        rig.driver.removeBinding("app:te")
        rig.driver.removePin("pin:app:/System/Applications/Calendar.app")
        rig.driver.removeExcludedApp("com.apple.keychainaccess")
        rig.host.chosen = .app("/Applications/1Password.app")
        rig.driver.addExcludedApp()
        await rig.driver.settled()
        rig.host.chosen = .paths(["/Users/alex/Scripts"])
        rig.driver.chooseScriptsFolder()
        await rig.driver.settled()
        #expect(rig.host.did.filter { $0.hasPrefix("choose") } == ["choose app", "choose scripts-folder"])
        #expect(rig.state.bindings.isEmpty)
        #expect(rig.state.pins.map(\.title) == ["Empty Trash"])
        #expect(rig.state.clipboardHistory.excludedApps.map(\.name) == ["1Password"])
        #expect(rig.state.scriptsFolder == "/Users/alex/Scripts")
        rig.driver.turnOffScripts()
        await rig.driver.settled()
        #expect(rig.state.scriptsFolder == nil)
        rig.driver.openScriptsFolder()
        rig.driver.resetDatabase()
        rig.driver.requestPermission(.finder)
        await rig.driver.settled()
        #expect(rig.state.scriptsFolder != nil)
        let methods = await rig.methods()
        #expect(methods.contains(Contract.Methods.PermissionsRequest.name))
        #expect(methods.contains(Contract.Methods.SettingsResetDatabase.name))
        #expect(methods.contains(Contract.Methods.ExcludedAppsAdd.name))
        #expect(methods.contains(Contract.Methods.Chosen.name))
        await rig.close()
    }

    @Test func resettingLearningIsSaidAsANote() async throws {
        let rig = await Rig()
        var resets = 0
        rig.driver.onReset = { resets += 1 }
        rig.driver.load()
        rig.driver.resetLearning()
        await rig.driver.settled()
        #expect(rig.driver.note == SettingsText.learningReset)
        // The panel is told, so rows ranked before it aren't kept.
        #expect(resets == 1)
        // The next change clears it.
        rig.driver.set(Contract.SettingsSetParams(justNow: false))
        await rig.driver.settled()
        #expect(rig.driver.note == nil)
        await rig.close()
    }

    /// A new hotkey is the core's to try: it asks the screen to hold it,
    /// and one macOS won't give leaves the one before, which is said.
    @Test func aHotkeyIsTriedByTheCore() async throws {
        let rig = await Rig()
        rig.mac.othersHold = [HotkeyCombo(accelerator: "Command+Shift+F")!]
        rig.driver.load()
        await rig.driver.settled()
        rig.driver.setHotkey("Command+Shift+F")
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Alt+Space")
        #expect(rig.driver.error == SettingsText.hotkeyRejected("Command+Shift+F", kept: "Alt+Space"))
        #expect(rig.driver.error?.hasPrefix("⇧⌘F couldn’t be set") == true)
        let results = await rig.core.received.compactMap { message -> JSONValue? in
            if case .request(let r) = message, r.method == Contract.Methods.HotkeyResult.name { return r.params?.objectValue?["ok"] }
            return nil
        }
        #expect(results.last == .bool(false))
        rig.driver.setHotkey("Control+Alt+Space")
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Control+Alt+Space")
        #expect(rig.driver.error == nil)
        #expect(rig.mac.holding.contains("Control+Alt+Space"))
        await rig.close()
    }

    /// The core's own change (an item's hotkey set from ⌘K) comes as an
    /// event and is shown.
    @Test func theCoresChangesAreTaken() async throws {
        let rig = await Rig()
        rig.driver.load()
        await rig.driver.settled()
        await rig.core.changeSettings { $0.bindings = [Contract.BindingRow(itemId: "app:te", title: "TextEdit", hotkey: "Control+Alt+T")] }
        let deadline = Date().addingTimeInterval(5)
        while rig.driver.state?.bindings.isEmpty != false, Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(rig.state.bindings.map(\.title) == ["TextEdit"])
        #expect(!rig.driver.event("launcher:results", data: .null))
        await rig.close()
    }

    @Test func whatTheCoreRefusesIsSaid() async throws {
        let rig = await Rig(FakeScenario(name: "no settings"))
        rig.driver.load()
        await rig.driver.settled()
        #expect(rig.driver.state == nil)
        #expect(rig.driver.error == "The fake core has no settings.")
        await rig.close()
    }

    @Test func theirWords() {
        #expect(SettingsText.retentionChoices(30) == [1, 7, 30, 90])
        #expect(SettingsText.retentionChoices(14) == [1, 7, 14, 30, 90])
        #expect(SettingsText.days(1) == "1 Day")
        #expect(SettingsText.confirmChoices(2) == [2, 5])
        #expect(SettingsText.permission(.unasked) == "Not Asked Yet")
        #expect(SettingsText.pin(Contract.PinRow(id: "x", title: "X", what: .hidden)).button == "Show")
        #expect(SettingsText.pin(Contract.PinRow(id: "x", title: "X", what: .pin, kind: .pdf)).note == "Pinned for PDFs")
        var settings = FakeScenario.sampleSettings()
        #expect(SettingsText.scripts(settings).hasPrefix("Off."))
        settings.scriptsFolder = "/s"
        settings.scripts.count = 1
        #expect(SettingsText.scripts(settings).hasPrefix("/s: 1 script listed."))
    }
}

/// The menu bar's menu.
@Suite struct MenuBarMenuTests {
    @Test func listsWhatTheCoreSaysAndTheLaunchersOwn() {
        let entries = MenuBarMenu.entries(menu: FakeScenario.sampleMenu, hotkey: "Alt+Space", hotkeyHeld: true, away: nil)
        #expect(entries == [
            .command("Open Launcher", .openLauncher, hotkey: "Alt+Space"),
            .separator,
            .heading("Timers"),
            .timer("Tea — ends at 14:05", cancel: .cancelTimer(id: "timer:tea")),
            .separator,
            .command("Pause Clipboard History for 5 Minutes", .pauseClipboard),
            .separator,
            .command("Launcher Settings…", .settings),
            .separator,
            .command("Quit Offlane Launcher", .quit),
            .command("Quit Offlane", .quitOfflane),
        ])
    }

    /// The menu's state is read with or without the list of outputs an
    /// earlier core sent with it: the menu shows the same either way.
    @Test func theMenuIsReadFromAnEarlierCoreToo() throws {
        let now = #"{"hotkey":"Alt+Space","downloads":[],"runs":[],"timers":[{"id":"timer:tea","name":"Tea","ends":"14:05"}],"clipboard":"on","nextTimer":1}"#
        let earlier = #"{"hotkey":"Alt+Space","outputs":[],"downloads":[],"runs":[],"timers":[{"id":"timer:tea","name":"Tea","ends":"14:05"}],"clipboard":"on","nextTimer":1}"#
        let read = try [now, earlier].map {
            try JSONDecoder().decode(Contract.LauncherMenuState.self, from: Data($0.utf8))
        }
        #expect(read[0].unknownFields.isEmpty)
        #expect(Array(read[1].unknownFields.keys) == ["outputs"])
        let entries = read.map {
            MenuBarMenu.entries(menu: Contract.LauncherMenu($0), hotkey: $0.hotkey, hotkeyHeld: true, away: nil)
        }
        #expect(entries[0] == entries[1])
        #expect(entries[0].contains(.timer("Tea — ends at 14:05", cancel: .cancelTimer(id: "timer:tea"))))
    }

    @Test func saysWhatIsWrongAndOffersResume() {
        let menu = Contract.LauncherMenu(downloads: [], timers: [], clipboard: .paused)
        let entries = MenuBarMenu.entries(menu: menu, hotkey: "Alt+Space", hotkeyHeld: false, away: "Offlane isn’t running")
        #expect(Array(entries.prefix(4)) == [
            .line("Offlane isn’t running"),
            .line("⌥Space is in use by another app"),
            .separator,
            .command("Open Launcher", .openLauncher, hotkey: nil),
        ])
        #expect(entries.contains(.command("Resume Clipboard History", .resumeClipboard)))
        // No answer from the core: the launcher's own entries only.
        let alone = MenuBarMenu.entries(menu: nil, hotkey: nil, hotkeyHeld: true, away: nil)
        #expect(alone.count == 6)
    }

    @Test func pausingIsTheCores() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "menu", menu: FakeScenario.sampleMenu))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "test").params)
        let asked = try await session.call(Contract.Methods.Menu.self, Contract.MenuParams(hotkey: "Alt+Space"))
        #expect(asked == FakeScenario.sampleMenu)
        _ = try await session.call(Contract.Methods.PauseClipboard.self, Contract.Nothing())
        #expect(await core.menu?.clipboard == .paused)
        _ = try await session.call(Contract.Methods.ResumeClipboard.self, Contract.Nothing())
        #expect(await core.menu?.clipboard == .on)
        _ = try await session.call(Contract.Methods.CancelTimer.self, Contract.CancelTimerParams(id: "timer:tea"))
        #expect(await core.menu?.timers == [])
        #expect(await core.problems == [])
        await session.close()
    }
}
