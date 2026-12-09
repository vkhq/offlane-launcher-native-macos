import Foundation
import Testing

@testable import LauncherKit

/// A driver over a session to a fake core in memory, greeted as the core
/// wants (`hello`, `subscribe` to every launcher topic, `launcher.attach`),
/// with what it hands the panel collected. The screen's requests go to a
/// `ScreenDriver` over a fake Mac's hotkeys and the rig's `host`.
@MainActor
final class DriverRig {
    let core: FakeCore
    let session: CoreSession
    let driver: PanelDriver
    let views: ViewDriver
    let mac = HotkeyMac()
    let hotkeys: HotkeyBook
    let screen: ScreenDriver
    let host = RecordingHost()
    var drawn: [ResultsShown] = []
    var actions: [PanelDriver.ActionsChange] = []
    var texts: [String] = []
    var hides = 0
    var results: [Contract.RunResult] = []
    var errors: [String] = []
    var launcherPresses = 0
    private var pumping: Task<Void, Never>?

    /// With `withHost`, effects are carried out by `host` (else left with a
    /// log line, as before a host is set); with `attach`, this connection is
    /// the core's screen.
    init(_ scenario: FakeScenario, withHost: Bool = true, attach: Bool = true) async {
        core = FakeCore(scenario: scenario)
        session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        driver = PanelDriver(core: session)
        views = ViewDriver(core: session)
        hotkeys = HotkeyBook(registrar: mac.registrar)
        screen = ScreenDriver(core: session, hotkeys: hotkeys, panel: driver)
        screen.host = host
        if withHost { driver.host = host }
        host.onHide = { [weak self] in self?.driver.hidden() }
        driver.onChange = { [weak self] in self?.drawn.append($0) }
        driver.onActions = { [weak self] in self?.actions.append($0) }
        driver.onSetText = { [weak self] in self?.texts.append($0) }
        driver.onHide = { [weak self] in self?.hides += 1 }
        driver.onRunResult = { [weak self] in self?.results.append($0) }
        driver.onError = { [weak self] in self?.errors.append("\($0)") }
        screen.onError = { [weak self] in self?.errors.append("\($0)") }
        screen.onLauncherHotkey = { [weak self] in self?.launcherPresses += 1 }
        let notifications = session.notifications
        let driver = driver
        let views = views
        let screen = screen
        pumping = Task { @MainActor in
            for await notification in notifications {
                guard case .event(let topic, let data) = CoreNotice(notification) else { continue }
                if screen.event(topic, data: data) { continue }
                if views.event(topic, data: data) { continue }
                driver.event(topic, data: data)
            }
        }
        do {
            _ = try await session.call(CoreHello.method, CoreHello(version: "test").params)
            _ = try await session.call(
                Contract.Connection.subscribeMethod, ["topics": .array(Contract.Topic.names.map { .string($0) })])
            if attach { _ = try await session.call(Contract.Methods.Attach.self, Contract.Nothing()) }
        } catch {
            Issue.record("greeting the fake core: \(error)")
        }
    }

    var last: ResultsShown { drawn.last ?? ResultsShown() }
    var titles: [String] { last.rows.map(\.title) }
    var selectedId: String? { last.rows.indices.contains(last.selected) ? last.rows[last.selected].id : nil }

    func until(_ what: String, seconds: Double = 5, _ condition: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("timed out waiting for \(what)")
    }

    func requests(_ method: String) async -> [JSONValue] {
        await core.received.compactMap { message in
            if case .request(let r) = message, r.method == method { return r.params ?? .null }
            if case .notification(let n) = message, n.method == method { return n.params ?? .null }
            return nil
        }
    }

    /// Types `text` a character at a time, as the field reports it.
    func type(_ text: String) {
        var typed = ""
        for character in text {
            typed.append(character)
            driver.key(.other)
            driver.edited(typed)
        }
    }

    /// Closes the session, first holding the fake core's conversation to
    /// the schema: nothing either side said may be out of it.
    func close() async {
        let problems = await core.problems
        #expect(problems.isEmpty, "\(problems)")
        pumping?.cancel()
        await session.close()
    }
}

/// Carries out nothing: notes what it was asked, in order, and answers as
/// told. Both the panel's host (effects) and the screen's (dialogs, the
/// selection).
@MainActor
final class RecordingHost: EffectHost, ScreenHost {
    var did: [String] = []
    var pastes = true
    var chosen: ScreenDriver.Choice = .cancelled
    var selection: String?
    var openFails: String?
    var onHide: () -> Void = {}

    func hidePanel() {
        did.append("hide")
        onHide()
    }

    func showPanel() { did.append("show") }
    func keepOpen() { did.append("keepOpen") }

    func open(_ open: Contract.EffectOpen) async throws {
        if let openFails { throw EffectError(openFails) }
        let what = open.url ?? open.path ?? open.app ?? "?"
        did.append("open \(what)" + (open.app != nil && (open.url ?? open.path) != nil ? " with \(open.app!)" : ""))
    }

    func reveal(_ paths: [String]) async throws { did.append("reveal \(paths.joined(separator: ","))") }

    func copy(_ copy: Contract.EffectCopy) throws {
        did.append("copy " + (copy.text ?? copy.files?.joined(separator: ",") ?? "png"))
    }

    func paste(_ paste: Contract.EffectPaste) async -> Bool {
        did.append("paste \(paste.content.text ?? "png")" + (pastes ? "" : " refused"))
        return pastes
    }

    func quickLook(_ path: String) throws { did.append("quickLook \(path)") }
    func openPage(_ request: Contract.OpenRequest) async throws { did.append("openPage") }

    func dragOut(_ paths: [String]) -> Bool {
        did.append("dragOut \(paths.joined(separator: ","))")
        return true
    }

    func expand(_ expand: Contract.EffectExpand) async -> Bool {
        did.append("expand \(Int(expand.erase)) \(expand.content.text)" + (pastes ? "" : " refused"))
        return pastes
    }

    func airDrop(_ paths: [String]) async throws { did.append("airDrop \(paths.joined(separator: ","))") }
    func beep() { did.append("beep") }
    func sound(_ sound: Contract.LauncherSound) { did.append("sound \(sound.rawValue)") }
    func menuBarNote(_ text: String) { did.append("menuBarNote \(text)") }

    // The screen's.
    func turnOn() { did.append("turnOn") }
    func turnOff() { did.append("turnOff") }

    func choose(_ choice: Contract.LauncherChoice) async -> ScreenDriver.Choice {
        did.append("choose \(choice.rawValue)")
        return chosen
    }

    func selectedText() async -> String? {
        did.append("selectedText")
        return selection
    }

    func askAccessibility() { did.append("askAccessibility") }
    func setOpenAtLogin(_ on: Bool) { did.append("openAtLogin \(on)") }
    func follow(_ pill: Contract.PillView?) { did.append("follow \(pill?.title ?? "gone")") }
    func showOverlay(_ overlay: Contract.OverlayView) { did.append("overlay \(overlay.id)") }
    func hideOverlay(_ id: String) { did.append("overlayHide \(id)") }
}
