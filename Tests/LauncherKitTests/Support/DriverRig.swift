import Foundation
import Testing

@testable import LauncherKit

/// A driver over a session to a fake core in memory, with what it hands
/// the panel collected.
@MainActor
final class DriverRig {
    let core: FakeCore
    let session: CoreSession
    let driver: PanelDriver
    var drawn: [ResultsShown] = []
    var actions: [PanelDriver.ActionsChange] = []
    var texts: [String] = []
    var hides = 0
    var results: [Contract.RunResult] = []
    var errors: [String] = []
    private var pumping: Task<Void, Never>?

    init(_ scenario: FakeScenario) async {
        core = FakeCore(scenario: scenario)
        session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        driver = PanelDriver(core: session)
        driver.onChange = { [weak self] in self?.drawn.append($0) }
        driver.onActions = { [weak self] in self?.actions.append($0) }
        driver.onSetText = { [weak self] in self?.texts.append($0) }
        driver.onHide = { [weak self] in self?.hides += 1 }
        driver.onRunResult = { [weak self] in self?.results.append($0) }
        driver.onError = { [weak self] in self?.errors.append("\($0)") }
        let notifications = session.notifications
        let driver = driver
        pumping = Task { @MainActor in
            for await notification in notifications {
                if case .event(let name, let payload) = CoreNotice(notification) { driver.event(name, payload: payload) }
            }
        }
    }

    var last: ResultsShown { drawn.last ?? ResultsShown() }
    var titles: [String] { last.rows.map(\.title) }
    var selectedId: String? { last.rows.indices.contains(last.selected) ? last.rows[last.selected].id : nil }

    func until(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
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

    func close() async {
        pumping?.cancel()
        await session.close()
    }
}

