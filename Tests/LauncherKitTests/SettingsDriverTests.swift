import Foundation
import Testing

@testable import LauncherKit

/// The Settings window's side of the core, through the fake core: every
/// control's call, the core's answers shown, its events taken, what is
/// wrong said.
@MainActor
@Suite struct SettingsDriverTests {
    @MainActor
    final class Rig {
        let core: FakeCore
        let session: CoreSession
        let driver: SettingsDriver
        var states: [Contract.LauncherSettingsState] = []
        private var pumping: Task<Void, Never>?

        init(_ scenario: FakeScenario = FakeScenario(name: "settings", settings: FakeScenario.sampleSettings())) async {
            core = FakeCore(scenario: scenario)
            session = CoreSession(channel: await core.connectInMemory())
            await session.start()
            driver = SettingsDriver(core: session)
            driver.onState = { [weak self] in self?.states.append($0) }
            let notifications = session.notifications
            let driver = driver
            pumping = Task { @MainActor in
                for await notification in notifications {
                    if case .event(let name, let payload) = CoreNotice(notification) { driver.event(name, payload: payload) }
                }
            }
        }

        var state: Contract.LauncherSettingsState { driver.state! }

        func methods() async -> [String] { await core.methods }

        func close() async {
            pumping?.cancel()
            await session.close()
        }
    }

    @Test func loadsAndChangesTheSettings() async throws {
        let rig = await Rig()
        rig.driver.load()
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Alt+Space")
        rig.driver.set(Contract.LauncherSettingsPatch(showInMenuBar: false))
        rig.driver.set(Contract.LauncherSettingsPatch(clipboardHistory: .init(retentionDays: 7)))
        rig.driver.set(Contract.LauncherSettingsPatch(confirmSeconds: 5))
        await rig.driver.settled()
        #expect(!rig.state.showInMenuBar)
        #expect(rig.state.clipboardHistory.retentionDays == 7)
        #expect(rig.state.confirmSeconds == 5)
        #expect(rig.states.count == 4)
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
        rig.driver.addExcludedApp(path: "/Applications/1Password.app")
        rig.driver.chooseScriptsFolder(path: "/Users/alex/Scripts")
        await rig.driver.settled()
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
        #expect(methods.contains(Contract.Methods.SettingsRequestPermission.name))
        #expect(methods.contains(Contract.Methods.SettingsResetDatabase.name))
        #expect(methods.contains(LauncherAnswers.addExcludedAppMethod))
        await rig.close()
    }

    @Test func resettingLearningIsSaidAsANote() async throws {
        let rig = await Rig()
        rig.driver.load()
        rig.driver.resetLearning()
        await rig.driver.settled()
        #expect(rig.driver.note == SettingsText.learningReset)
        // The next change clears it.
        rig.driver.set(Contract.LauncherSettingsPatch(justNow: false))
        await rig.driver.settled()
        #expect(rig.driver.note == nil)
        await rig.close()
    }

    /// A hotkey macOS won't give isn't sent: the one before stays, and
    /// that is said. One it gives is sent.
    @Test func aHotkeyIsTriedBeforeItIsSent() async throws {
        let rig = await Rig()
        rig.driver.tryHotkey = { $0 == "Command+Shift+F" ? .taken : .held }
        rig.driver.load()
        await rig.driver.settled()
        rig.driver.setHotkey("Command+Shift+F")
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Alt+Space")
        #expect(rig.driver.error == SettingsText.hotkeyRejected("Command+Shift+F", kept: "Alt+Space"))
        #expect(rig.driver.error?.hasPrefix("⇧⌘F couldn’t be set") == true)
        #expect(await !rig.methods().contains(Contract.Methods.SettingsSet.name))
        rig.driver.setHotkey("Control+Alt+Space")
        await rig.driver.settled()
        #expect(rig.state.hotkey == "Control+Alt+Space")
        #expect(rig.driver.error == nil)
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
        #expect(!rig.driver.event("launcher.results", payload: .null))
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
            .timer("Tea — 4:12 left", cancel: .cancelTimer(itemId: "timer:tea")),
            .separator,
            .command("Pause Clipboard History for 5 Minutes", .pauseClipboard),
            .separator,
            .command("Launcher Settings…", .settings),
            .separator,
            .command("Quit Offlane Launcher", .quit),
        ])
    }

    @Test func saysWhatIsWrongAndOffersResume() {
        let menu = LauncherAnswers.Menu(clipboard: .init(paused: true, until: "until 14:05"))
        let entries = MenuBarMenu.entries(menu: menu, hotkey: "Alt+Space", hotkeyHeld: false, away: "Offlane isn’t running")
        #expect(Array(entries.prefix(4)) == [
            .line("Offlane isn’t running"),
            .line("⌥Space is in use by another app"),
            .separator,
            .command("Open Launcher", .openLauncher, hotkey: nil),
        ])
        #expect(entries.contains(.command("Resume Clipboard History (Paused until 14:05)", .resumeClipboard)))
        // No answer from the core: the launcher's own entries only.
        let alone = MenuBarMenu.entries(menu: nil, hotkey: nil, hotkeyHeld: true, away: nil)
        #expect(alone.count == 5)
    }

    @Test func pausingIsTheCores() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "menu", menu: FakeScenario.sampleMenu))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        #expect(try await session.menu() == FakeScenario.sampleMenu)
        let paused = try await session.pauseClipboard(minutes: MenuBarMenu.pauseMinutes)
        #expect(paused.clipboard?.paused == true)
        #expect(try await session.pauseClipboard(minutes: 0).clipboard?.paused == false)
        await session.close()
    }
}
