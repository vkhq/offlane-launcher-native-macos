#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// Each Settings pane as the window shows it, in light and dark, with the
/// core's sample settings (a hotkey for TextEdit, a scripts folder, a
/// database the core can't read); and the window with no core.
@MainActor
final class SettingsSnapshotTests: XCTestCase {
    var session: CoreSession?

    override func tearDown() async throws {
        await session?.close()
    }

    static var settings: Contract.LauncherSettingsState {
        var state = FakeScenario.sampleSettings(bindings: [
            Contract.BindingRow(itemId: "app:TextEdit", title: "TextEdit", alias: "te", hotkey: "Control+Alt+T"),
            Contract.BindingRow(itemId: "command:clipboard-history", title: "Clipboard History", hotkey: "Command+Shift+V"),
        ])
        state.scripts = Contract.LauncherSettingsStateScripts(count: 3)
        state.scriptsFolder = "/Users/alex/Scripts"
        state.databaseProblem = Contract.LauncherSettingsStateDatabaseProblem(
            message: "The encrypted data couldn't be opened with this Mac's key.", resets: .all)
        return state
    }

    func model(_ settings: Contract.LauncherSettingsState?) async throws -> SettingsModel {
        let core = FakeCore(scenario: FakeScenario(name: "settings", settings: settings))
        let session = CoreSession(channel: await core.connectInMemory())
        self.session = session
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "snapshots").params)
        let driver = SettingsDriver(core: session)
        let model = SettingsModel(driver: driver)
        model.loginState = { .off }
        model.coreAccessibility = { _ in true }
        model.reload()
        await driver.settled()
        // The core's word on Accessibility comes in its own task: in before
        // anything is drawn, so no pane changes under the snapshot.
        for _ in 0..<500 where !model.accessibility { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.accessibility, "the core's Accessibility never came")
        try await Task.sleep(for: .milliseconds(100))
        return model
    }

    static let size = CGSize(width: SettingsLook.width, height: SettingsLook.height)

    func testEachPane() async throws {
        let model = try await model(Self.settings)
        XCTAssertNotNil(model.state)
        // The first switches drawn in the process have been drawn a shade
        // off now and then (every knob of the first pane, 0.33%): one draw,
        // not compared, before those that are.
        _ = try Snapshot.render(SettingsPaneKind.launcher.view(model), size: Self.size, look: .dark)
        for kind in SettingsPaneKind.allCases {
            for look in Snapshot.Look.allCases {
                try Snapshot.check("settings-\(kind.rawValue)", kind.view(model), look: look, size: Self.size)
            }
        }
    }

    func testWithoutTheCore() async throws {
        let model = try await model(nil)
        model.setAway("Offlane isn't running.")
        for look in Snapshot.Look.allCases {
            try Snapshot.check("settings-away", SettingsPaneKind.launcher.view(model), look: look, size: Self.size)
        }
    }
}
#endif
