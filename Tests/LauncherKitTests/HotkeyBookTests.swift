import Foundation
import Testing

@testable import LauncherKit

/// The hotkeys the launcher holds as the core asks, against a registrar
/// that plays macOS: it gives each combination once, and keeps some as
/// another app's.
@MainActor
@Suite struct HotkeyBookTests {
    @Test func holdsTheLaunchersAndItemsAndSaysWhichWasPressed() {
        let mac = HotkeyMac()
        let book = HotkeyBook(registrar: mac.registrar)
        var pressed: [HotkeyBook.Target] = []
        book.onPress = { pressed.append($0) }
        #expect(book.holdLauncher("Alt+Space") == .held)
        #expect(book.register(item: "Control+Alt+T") == .held)
        #expect(mac.holding == ["Alt+Space", "Control+Alt+T"])
        mac.press("Control+Alt+T")
        mac.press("Alt+Space")
        #expect(pressed == [.item("Control+Alt+T"), .launcher])
        #expect(book.launcherOK)
    }

    /// Another app holds it: said as taken; the launcher's hotkey before it
    /// stays held.
    @Test func aHotkeyAnotherAppHoldsIsTaken() {
        let mac = HotkeyMac()
        mac.othersHold = [HotkeyCombo(accelerator: "Command+Shift+F")!]
        let book = HotkeyBook(registrar: mac.registrar)
        #expect(book.holdLauncher("Alt+Space") == .held)
        #expect(book.holdLauncher("Command+Shift+F") == .taken)
        #expect(mac.holding == ["Alt+Space"])
        #expect(book.register(item: "Command+Shift+F") == .taken)
        #expect(book.register(item: "Hyper+Nothing") == .unreadable)
        #expect(book.holdLauncher("Control+Alt+Space") == .held)
        #expect(mac.holding == ["Control+Alt+Space"])
    }

    /// An item asking for the launcher's keys doesn't get them.
    @Test func theLaunchersHotkeyIsKeptInAClash() {
        let mac = HotkeyMac()
        let book = HotkeyBook(registrar: mac.registrar)
        _ = book.holdLauncher("Alt+Space")
        #expect(book.register(item: "Alt+Space") == .taken)
        var pressed: [HotkeyBook.Target] = []
        book.onPress = { pressed.append($0) }
        mac.press("Alt+Space")
        #expect(pressed == [.launcher])
    }

    @Test func unregisterAndTurnOffLetGo() {
        let mac = HotkeyMac()
        let book = HotkeyBook(registrar: mac.registrar)
        _ = book.holdLauncher("Alt+Space")
        _ = book.register(item: "Control+Alt+T")
        _ = book.register(item: "Control+Alt+G")
        book.unregister(item: "Control+Alt+T")
        #expect(mac.holding == ["Alt+Space", "Control+Alt+G"])
        book.clear()
        #expect(mac.holding.isEmpty)
        // Off, there is no hotkey to fail.
        #expect(book.launcherOK)
    }

    /// While a field records, nothing is held, so the keys reach it; an item
    /// asked for meanwhile is held once recording ends.
    @Test func recordingLetsGoOfEveryHotkeyUntilItIsDone() {
        let mac = HotkeyMac()
        let book = HotkeyBook(registrar: mac.registrar)
        _ = book.holdLauncher("Alt+Space")
        _ = book.register(item: "Control+Alt+T")
        book.pause()
        #expect(mac.holding.isEmpty)
        #expect(book.register(item: "Control+Alt+G") == .held)
        #expect(mac.holding.isEmpty)
        book.resume()
        #expect(mac.holding == ["Alt+Space", "Control+Alt+T", "Control+Alt+G"])
    }

    /// The core's new launcher hotkey while recording: recording is over,
    /// and it is held in place of the one before.
    @Test func aNewLauncherHotkeyEndsRecording() {
        let mac = HotkeyMac()
        let book = HotkeyBook(registrar: mac.registrar)
        _ = book.holdLauncher("Alt+Space")
        book.pause()
        #expect(book.holdLauncher("Control+Alt+Space") == .held)
        #expect(!book.isPaused)
        #expect(mac.holding == ["Control+Alt+Space"])
    }
}

/// The screen's side of the core's requests, through the fake core: the
/// hotkeys held as asked and answered, what the screen knows told, a run
/// followed near the pointer, another connection taking over.
@MainActor
@Suite struct ScreenDriverTests {
    @Test func attachingHoldsWhatTheSettingsSay() async {
        let rig = await DriverRig(FakeScenario(
            name: "screen",
            settings: FakeScenario.sampleSettings(bindings: [
                Contract.BindingRow(itemId: "app:te", title: "TextEdit", hotkey: "Control+Alt+T"),
                Contract.BindingRow(itemId: "app:cal", title: "Calendar", alias: "cal"),
            ])))
        await rig.until("held") { rig.mac.holding == ["Alt+Space", "Control+Alt+T"] }
        #expect(rig.host.did.first == "turnOn")
        await rig.until("answered") { (await rig.requests(Contract.Methods.HotkeyResult.name)).count == 2 }
        #expect(await rig.requests(Contract.Methods.HotkeyResult.name).allSatisfy { $0.objectValue?["ok"] == .bool(true) })
        await rig.close()
    }

    @Test func turnedOffLetsGoOfEverything() async {
        var settings = FakeScenario.sampleSettings()
        settings.enabled = false
        let rig = await DriverRig(FakeScenario(name: "off", settings: settings))
        await rig.until("turned off") { rig.host.did.contains("turnOff") }
        #expect(rig.mac.holding.isEmpty)
        await rig.close()
    }

    @Test func whatOnlyTheScreenKnowsIsTold() async {
        let rig = await DriverRig(FakeScenario(name: "context"))
        rig.screen.report(Contract.LauncherScreenContext(visible: true, trusted: false))
        rig.screen.report(Contract.LauncherScreenContext(canPaste: true))
        await rig.until("told") { await rig.core.context.canPaste == true }
        #expect(await rig.core.context.visible == true)
        #expect(await rig.core.context.trusted == false)
        #expect(rig.screen.told == Contract.LauncherScreenContext(visible: true, canPaste: true, trusted: false))
        rig.screen.reattached()
        await rig.until("told again") { (await rig.requests(Contract.Methods.Context.name)).count == 3 }
        await rig.close()
    }

    @Test func requestsAskedOfTheScreenAreDone() async {
        let rig = await DriverRig(FakeScenario(name: "asks"))
        await rig.core.ask(.askAccessibility(.init()))
        await rig.core.ask(.openAtLogin(.init(on: true)))
        await rig.until("done") { rig.host.did == ["askAccessibility", "openAtLogin true"] }
        rig.host.selection = "hello"
        let said = await rig.core.ask(.selection(.init(id: await rig.core.nextAskId())))
        #expect(said?.objectValue?["selection"]?.objectValue?["text"] == "hello")
        await rig.close()
    }

    @Test func aRunIsFollowedUntilItHasGone() async {
        let pill = Contract.PillView(title: "Converting", detail: "movie.mov", state: .running, progress: 0.5)
        let rig = await DriverRig(FakeScenario(name: "pill", pills: ["run-1": [pill, nil]]))
        await rig.core.ask(.followRun(.init(runId: "run-1")))
        await rig.until("followed") { rig.host.did == ["follow Converting"] }
        #expect(rig.screen.following == "run-1")
        await rig.core.ask(.runsChanged(.init()))
        await rig.until("gone") { rig.host.did == ["follow Converting", "follow gone"] }
        #expect(rig.screen.following == nil)
        await rig.close()
    }

    /// Another launcher became the screen: this one is told.
    @Test func anotherScreenTakesOver() async {
        let rig = await DriverRig(FakeScenario(name: "two"))
        var detached = 0
        rig.screen.onDetached = { detached += 1 }
        let other = CoreSession(channel: await rig.core.connectInMemory())
        await other.start()
        _ = try? await other.call(CoreHello.method, CoreHello(version: "other").params)
        _ = try? await other.call(Contract.Methods.Attach.self, Contract.Nothing())
        await rig.until("detached") { detached == 1 }
        await other.close()
        await rig.close()
    }
}
