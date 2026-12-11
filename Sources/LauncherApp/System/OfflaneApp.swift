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

    /// Opens it in front, once its bundle is whole (`BundleGates`); false
    /// if there is none to open.
    @discardableResult
    static func open(launcher bundle: URL = Bundle.main.bundleURL) -> Bool {
        guard location(launcher: bundle) != nil else { return false }
        BundleGates.shared.offlane.request()
        return true
    }
}
#endif
