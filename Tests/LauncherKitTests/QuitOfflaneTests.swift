import Foundation
import Testing

@testable import LauncherKit

/// Quit Offlane from the menu bar: `core.quit`, asked again with `force`
/// only once the person says Quit; the core says `core:quitting` as it
/// stops.
@MainActor
@Suite(.serialized) struct QuitOfflaneTests {
    private func greeted(_ work: FakeScenario.Work) async throws -> (FakeCore, CoreSession) {
        let core = FakeCore(scenario: FakeScenario(name: "quit", work: work))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "test").params)
        _ = try await session.call(
            Contract.Connection.subscribeMethod, try JSONValue(encoding: Contract.Connection.Topics(topics: Contract.Topic.names)))
        return (core, session)
    }

    @Test func nothingRunningNeedsNoQuestion() async throws {
        let (core, session) = try await greeted(.init())
        var asked: [QuitOfflane.Question] = []
        let outcome = try await QuitOfflane.quit(session) { asked.append($0); return false }
        #expect(outcome == .stopped)
        #expect(asked.isEmpty)
        #expect(await core.quitAsks == [false])
        #expect(await core.quitting)
        #expect(await core.problems.isEmpty)
    }

    @Test func withWorkCancelKeepsItRunning() async throws {
        let (core, session) = try await greeted(.init(jobs: 2, downloads: 1))
        var asked: [QuitOfflane.Question] = []
        let outcome = try await QuitOfflane.quit(session) { asked.append($0); return false }
        #expect(outcome == .cancelled)
        #expect(asked == [QuitOfflane.Question(
            message: "Quit Offlane?", detail: "2 jobs and 1 download will stop.", buttons: ["Cancel", "Quit"])])
        #expect(await core.quitAsks == [false])
        #expect(await !core.quitting)
        #expect(await core.problems.isEmpty)
    }

    @Test func withWorkQuitForcesIt() async throws {
        let (core, session) = try await greeted(.init(jobs: 1))
        let outcome = try await QuitOfflane.quit(session) { _ in true }
        #expect(outcome == .stopped)
        #expect(await core.quitAsks == [false, true])
        #expect(await core.quitting)
        #expect(await core.problems.isEmpty)
    }

    /// What the question says would stop.
    @Test func whatWouldStop() {
        #expect(QuitOfflane.stops(jobs: 2, downloads: 1) == "2 jobs and 1 download will stop.")
        #expect(QuitOfflane.stops(jobs: 1, downloads: 0) == "1 job will stop.")
        #expect(QuitOfflane.stops(jobs: 0, downloads: 3) == "3 downloads will stop.")
        #expect(QuitOfflane.stops(jobs: 0, downloads: 0) == "What Offlane is doing will stop.")
    }

    /// Quit Offlane is the menu's last entry, after the launcher's own Quit.
    @Test func lastInTheMenu() {
        let entries = MenuBarMenu.entries(menu: nil, hotkey: nil, hotkeyHeld: false, away: "Offlane isn't running")
        #expect(entries.suffix(2) == [.command("Quit Offlane Launcher", .quit), .command("Quit Offlane", .quitOfflane)])
    }
}
