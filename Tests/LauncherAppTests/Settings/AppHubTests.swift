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

    static func done(hide: Bool, toast: String) -> JSONValue {
        (try? JSONValue(encoding: Contract.RunDone.with([], hide: hide, toast: toast))) ?? .null
    }

    static var hubScenario: FakeScenario {
        FakeScenario(
            name: "hub",
            runs: [
                "app:TextEdit": [done(hide: true, toast: "Opened TextEdit")],
                "timer:tea cancel-timer": [done(hide: false, toast: "Tea cancelled")],
            ],
            settings: FakeScenario.sampleSettings(bindings: [textEdit]),
            menu: FakeScenario.sampleMenu)
    }

    func hub(_ mac: TestHotkeys, notices: @escaping (String) -> Void = { _ in }) -> (AppHub, MenuBarItem) {
        let menuBar = MenuBarItem()
        let hub = AppHub(link: link, panel: controller, panelCore: joined, menuBar: menuBar, registrar: mac.registrar)
        hub.notice = notices
        addTeardownBlock { @MainActor in
            NSStatusBar.system.removeStatusItem(menuBar.statusItem)
            hub.settingsWindow.close()
        }
        return (hub, menuBar)
    }

    func hotkeyReports(_ core: FakeCore) async -> [JSONValue] {
        await core.received.compactMap { message in
            if case .notification(let n) = message, n.method == LauncherAnswers.hotkeysMethod { return n.params }
            return nil
        }
    }

    /// The hotkeys the core's settings ask for are held, which are held is
    /// told to the core, and its changes are followed.
    func testHotkeysFollowTheCoresSettings() async throws {
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        let (hub, _) = hub(mac)
        try await eventually("the settings' hotkeys held") { mac.holds("Alt+Space") && mac.holds("Control+Alt+T") }
        try await eventually("told to the core") {
            await self.hotkeyReports(core).last == ["launcher": true, "items": [["itemId": "app:TextEdit", "ok": true]]]
        }
        // The launcher's toggles the panel.
        mac.press("Alt+Space")
        XCTAssertTrue(controller.isShown)
        mac.press("Alt+Space")
        try await eventually("hidden") { !self.controller.isShown }
        // The core's own change: the item's hotkey deleted elsewhere.
        await core.changeSettings { $0.bindings = [] }
        try await eventually("let go of") { !mac.holds("Control+Alt+T") }
        XCTAssertTrue(mac.holds("Alt+Space"))
        // Turned off: none, and no icon.
        hub.settings.set(Contract.LauncherSettingsPatch(enabled: false))
        try await eventually("none held") { mac.held.isEmpty }
        XCTAssertFalse(hub.menuBar.statusItem.isVisible)
    }

    /// Another app holds the launcher's hotkey: the menu and Settings say
    /// so, the core is told, and Settings' suggestion takes another.
    func testATakenHotkeyIsSaidAndAnotherOffered() async throws {
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        mac.othersHold = [HotkeyCombo(accelerator: "Alt+Space")!]
        let (hub, menuBar) = hub(mac)
        try await eventually("the settings") { hub.settingsModel.state != nil }
        XCTAssertEqual(hub.settingsModel.state?.hotkeyOk, false)
        XCTAssertEqual(menuBar.menu.items.first?.title, "⌥Space is in use by another app")
        try await eventually("told to the core") { await self.hotkeyReports(core).last?.objectValue?["launcher"] == false }
        // Settings' Use ⌃⌥Space: tried, held, then saved.
        hub.settingsModel.setHotkey(SettingsText.fallbackHotkey)
        try await eventually("saved") { await core.settings?.hotkey == SettingsText.fallbackHotkey }
        XCTAssertTrue(mac.holds(SettingsText.fallbackHotkey))
        try await eventually("shown as held") { hub.settingsModel.state?.hotkeyOk == true }
        XCTAssertEqual(menuBar.menu.items.first?.title, "Open Launcher")
        // One another app holds isn't sent; the one before stays.
        mac.othersHold.insert(HotkeyCombo(accelerator: "Command+Shift+F")!)
        hub.settingsModel.setHotkey("Command+Shift+F")
        XCTAssertEqual(hub.settingsModel.error, SettingsText.hotkeyRejected("Command+Shift+F", kept: SettingsText.fallbackHotkey))
        let kept = await core.settings?.hotkey
        XCTAssertEqual(kept, SettingsText.fallbackHotkey)
    }

    /// An item's hotkey runs it with the panel not up; what it says is the
    /// notice's.
    func testAnItemsHotkeyRunsItWithoutThePanel() async throws {
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        var notices: [String] = []
        _ = hub(mac) { notices.append($0) }
        try await eventually("held") { mac.holds("Control+Alt+T") }
        mac.press("Control+Alt+T")
        try await eventually("the note") { notices == ["Opened TextEdit"] }
        XCTAssertFalse(controller.isShown)
        let run = await core.received.compactMap { message -> JSONObject? in
            if case .request(let r) = message, r.method == LauncherAnswers.runMethod { return r.params?.objectValue }
            return nil
        }.last
        XCTAssertEqual(run?["itemId"], "app:TextEdit")
        XCTAssertEqual(run?["hotkey"], true)
    }

    /// While a form's hotkey field records, no hotkey is held, so the keys
    /// pressed reach it.
    func testRecordingLetsGoOfTheHotkeys() async throws {
        _ = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        _ = hub(mac)
        try await eventually("held") { mac.held.count == 2 }
        controller.views.recording = true
        XCTAssertTrue(mac.held.isEmpty)
        controller.views.recording = false
        XCTAssertEqual(mac.held.count, 2)
    }

    /// The menu's entries do what they say, through the core where they
    /// are the core's.
    func testTheMenusCommands() async throws {
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        var notices: [String] = []
        let (hub, menuBar) = hub(mac) { notices.append($0) }
        menuBar.menuNeedsUpdate(menuBar.menu)
        try await eventually("the core's entries") { menuBar.menu.items.contains { $0.title == "Tea — 4:12 left" } }
        hub.menuCommand(.cancelTimer(itemId: "timer:tea"))
        try await eventually("cancelled") { notices == ["Tea cancelled"] }
        hub.menuCommand(.pauseClipboard)
        try await eventually("paused") { menuBar.listed?.clipboard?.paused == true }
        XCTAssertTrue(menuBar.menu.items.contains { $0.title.hasPrefix("Resume Clipboard History") })
        let pause = await core.received.compactMap { message -> JSONValue? in
            if case .request(let r) = message, r.method == LauncherAnswers.clipboardPauseMethod { return r.params }
            return nil
        }
        XCTAssertEqual(pause, [["minutes": 5]])
        hub.menuCommand(.openLauncher)
        XCTAssertTrue(controller.isShown)
        hub.menuCommand(.settings)
        XCTAssertFalse(controller.isShown)
        XCTAssertTrue(hub.settingsWindow.window?.isVisible == true)
    }

    /// The Settings window: its toolbar of panes, the core's settings in
    /// them, a change sent and followed by the launcher's own parts.
    func testTheSettingsWindow() async throws {
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        let (hub, menuBar) = hub(mac)
        hub.showSettings()
        let window = try XCTUnwrap(hub.settingsWindow.window)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.title, "Launcher")
        XCTAssertEqual(hub.settingsWindow.tabs.tabViewItems.map(\.label),
                       ["Launcher", "Aliases & Hotkeys", "Clipboard", "Scripts", "Permissions", "Data"])
        try await eventually("the settings") { hub.settingsModel.state != nil }
        hub.settingsModel.set(Contract.LauncherSettingsPatch(showInMenuBar: false))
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
        let core = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        let (hub, _) = hub(mac)
        server?.stop()
        await core.dropAll()
        try await eventually("away") { hub.settingsModel.away != nil }
        XCTAssertTrue(mac.holds("Alt+Space"), "the hotkey stays while the core is away")
    }
}
#endif
