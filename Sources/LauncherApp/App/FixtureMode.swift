#if canImport(AppKit)
import AppKit
import LauncherKit

/// Fixture mode (`--fixture <state>`, e.g. `--fixture 14-actions`): the
/// panel shows a reference state as the reference page drew it (the rows,
/// the footer and the ⌘K panel it was given, from the app's
/// Resources/Fixtures), kept open, for looking at the launcher without a
/// core. ↑/↓ move the selection, ⌘K opens and closes the state's action
/// panel, Esc hides; ⌥Space shows it again.
@MainActor
enum FixtureMode {
    static func name(in arguments: [String]) -> String? {
        guard let at = arguments.firstIndex(of: "--fixture"), arguments.indices.contains(at + 1) else { return nil }
        return arguments[at + 1]
    }

    static func shown(_ name: String) -> ResultsShown? {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Fixtures") else { return nil }
        let file = folder.appendingPathComponent("\(name).json")
        return (try? ReferenceShot.load(file))?.shown
    }

    static func start(_ name: String, on panel: PanelController) {
        guard let shown = shown(name) else {
            NSLog("Offlane Launcher: no fixture named \(name) in Resources/Fixtures")
            return
        }
        var rows = shown
        rows.actions = nil
        panel.onShow.append { [weak panel] in
            panel?.field.stringValue = shown.query
            panel?.results.restore(rows)
        }
        panel.actionsFor = { shown.actions }
        panel.show()
        panel.keepOpen(true)
        if shown.actions != nil { panel.toggleActions() }
    }
}
#endif
