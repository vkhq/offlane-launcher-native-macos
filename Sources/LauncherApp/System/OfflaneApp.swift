#if canImport(AppKit)
import AppKit
import LauncherKit

/// Offlane itself, for the notice's Open Offlane: the Offlane.app the
/// launcher ships inside, else the one Launch Services knows by its id.
@MainActor
enum OfflaneApp {
    static func location(launcher bundle: URL = Bundle.main.bundleURL) -> URL? {
        if let app = ContainingApp.offlaneApp(launcherBundle: bundle.path) { return URL(fileURLWithPath: app) }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: CoreIdentity.identifier)
    }

    /// Opens it in front; false if there is none to open.
    @discardableResult
    static func open(launcher bundle: URL = Bundle.main.bundleURL) -> Bool {
        guard let app = location(launcher: bundle) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in
            if let error { NSLog("Offlane Launcher: couldn't open Offlane: \(error.localizedDescription)") }
        }
        return true
    }
}
#endif
