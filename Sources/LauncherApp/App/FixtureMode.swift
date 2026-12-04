#if canImport(AppKit)
import AppKit
import LauncherKit

/// Fixture mode (`--fixture <state>`, e.g. `--fixture 14-actions`): the
/// panel shows a recorded state (realistic rows, a bar and a ⌘K list, from
/// the app's Resources/Fixtures), served by a fake core in this process,
/// kept open, for looking at the launcher without a core. The keys work as they do
/// with the core, asking the fake core (which knows only the state's own
/// text and ⌘K list): ↑/↓ move the selection, ⌘K opens and closes the
/// state's action panel, Esc clears the text and then hides; ⌥Space shows
/// it again. `--fixture effects` is a tour of the effects instead
/// (`FakeScenario.effectsTour`); `--fixture idle` is the same fake core
/// served over a Unix socket in this process, the panel not shown: the
/// launcher as it is between uses, for measuring it idle.
@MainActor
enum FixtureMode {
    static func name(in arguments: [String]) -> String? {
        guard let at = arguments.firstIndex(of: "--fixture"), arguments.indices.contains(at + 1) else { return nil }
        return arguments[at + 1]
    }

    static func shown(_ name: String) -> ResultsShown? {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Fixtures") else { return nil }
        let file = folder.appendingPathComponent("\(name).json")
        return (try? RecordedShot.load(file))?.shown
    }

    /// Shows the state through a fake core in this process: the fake core
    /// serves what was recorded, and the panel asks it, as it will
    /// ask the core. Returns the link and the panel's driver, for the caller
    /// to keep.
    @discardableResult
    static func start(_ name: String, on panel: PanelController) -> (CoreLink, PanelCore)? {
        if name == FakeScenario.effectsTourName { return tour(on: panel) }
        if name == idleName { return idle(on: panel) }
        guard let recorded = shown(name) else {
            NSLog("Offlane Launcher: no fixture named \(name) in Resources/Fixtures")
            return nil
        }
        let away = recorded.footer?.said == CoreAway.note
        let core = FakeCore(scenario: FakeScenario(recorded: recorded, name: name, away: away))
        let link = CoreLink.toFake(core)
        let panelCore = PanelCore(panel: panel, link: link, fixture: true)
        link.start()
        let played = Played()
        panel.actionsFor = { played.shown?.actions }
        panel.onShow.append { [weak panel] in
            guard let panel else { return }
            panel.field.stringValue = recorded.query
            Task { @MainActor in
                do {
                    let shown = try await RecordedState.replay(recorded, through: link.connection, away: away)
                    played.shown = shown
                    var rows = shown
                    rows.actions = nil
                    panel.results.restore(rows)
                    panel.results.setAway(away)
                    let selected = rows.rows.indices.contains(rows.selected) ? rows.rows[rows.selected] : nil
                    var footers: [String: [FooterShown.Entry]] = [:]
                    if let selected, let entries = rows.footer?.entries { footers[selected.id] = entries }
                    panelCore.driver.adopt(rows, footers: footers)
                    if let list = shown.actions, let selected, !panel.actions.isOpen {
                        panel.toggleActions()
                        panelCore.driver.actionsOpened(for: selected.id, filter: list.filter)
                    }
                } catch {
                    NSLog("Offlane Launcher: the fake core didn't play \(name): \(error)")
                }
            }
        }
        panel.show()
        panel.keepOpen(true)
        return (link, panelCore)
    }

    /// `--fixture effects`: a fake core that answers with every effect, on
    /// things every Mac has, through the panel's usual path (shown, searched,
    /// run); the panel hides as it does with the core, and ⌥Space brings it
    /// back.
    static func tour(on panel: PanelController) -> (CoreLink, PanelCore) {
        let link = CoreLink.toFake(FakeCore(scenario: .effectsTour))
        let panelCore = PanelCore(panel: panel, link: link)
        link.start()
        panel.show()
        return (link, panelCore)
    }

    static let idleName = "idle"
    /// The socket's server, kept while the app runs.
    private static var server: FakeCoreServer?

    /// `--fixture idle`: the tour's fake core over a socket, the panel not
    /// shown.
    static func idle(on panel: PanelController) -> (CoreLink, PanelCore)? {
        let path = FakeCoreServer.temporaryPath()
        do {
            server = try FakeCoreServer(path: path, core: FakeCore(scenario: .effectsTour))
        } catch {
            NSLog("Offlane Launcher: the fake core couldn't serve \(path): \(error)")
            return nil
        }
        let link = CoreLink(CoreConnector.connection(trust: .development, hello: CoreHello(), path: { path }))
        let panelCore = PanelCore(panel: panel, link: link)
        link.start()
        return (link, panelCore)
    }

    /// What the fake core played, for ⌘K.
    @MainActor
    final class Played {
        var shown: ResultsShown?
    }
}
#endif
