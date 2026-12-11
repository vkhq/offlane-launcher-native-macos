#if canImport(AppKit)
import AppKit
import LauncherKit

/// What the launcher starts from Offlane's bundle, each behind a
/// `StartGate`: the core, Offlane itself and the launcher's own new copy
/// are started only from a whole bundle (Offlane.app's and the launcher's
/// versions on disk unchanged for 3 s and their signatures valid), so an
/// update part way through replacing the bundle starts nothing from it.
@MainActor
final class BundleGates {
    static let shared = BundleGates()

    /// The launcher's own bundle (none for a build run from the package).
    let launcher: URL?
    /// How the core is trusted: what Offlane.app's signature must meet.
    let trust: CoreTrust
    /// Whether the launcher has a connection to the core now.
    var coreConnected: () -> Bool = { false }

    private(set) lazy var core = StartGate("the core", deps: deps()) { [weak self] done in
        guard let self else { return }
        switch CoreStarter.start(trust: self.trust) {
        case .failure(let failure):
            done(.failed(failure.why))
        case .success(let process):
            // Ended: no connection, and its process gone.
            done(.running(alive: { [weak self] in process.isRunning || (self?.coreConnected() ?? false) }))
        }
    }

    private(set) lazy var offlane = StartGate("Offlane", deps: deps()) { done in
        guard let app = OfflaneApp.location() else { return done(.failed("there is no Offlane.app")) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        Self.open(app, configuration, done)
    }

    private(set) lazy var newCopy = StartGate("the launcher's new copy", deps: deps()) { [weak self] done in
        guard let bundle = self?.launcher else { return done(.failed("the launcher isn't an app bundle")) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = AfterUpdate.arguments(oldProcess: ProcessInfo.processInfo.processIdentifier)
        Self.open(bundle, configuration, done)
    }

    init(launcher: URL? = BundleGates.ownBundle(), trust: CoreTrust = CoreTrust.forThisLauncher().trust) {
        self.launcher = launcher
        self.trust = trust
    }

    /// The next hotkey, menu bar click or lost connection: a start that
    /// gave up is tried again (the core's only while it isn't reached).
    /// Offlane itself is tried again by the next Open Offlane, not here, so
    /// a hotkey never brings it forward.
    func nudge() {
        if !coreConnected() { core.again() }
        newCopy.again()
    }

    // MARK: The bundles

    static func ownBundle() -> URL? {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "app" ? bundle : nil
    }

    /// Offlane.app and the launcher, as found now.
    private func bundles() -> (offlane: URL?, launcher: URL?) {
        (OfflaneApp.location(launcher: launcher ?? Bundle.main.bundleURL), launcher)
    }

    private func deps() -> StartGate.Deps {
        let trust = trust
        return StartGate.Deps(
            now: { ProcessInfo.processInfo.systemUptime },
            later: { seconds, run in
                Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
                    MainActor.assumeIsolated { run() }
                }
            },
            versions: { [weak self] in
                guard let self else { return [] }
                let (offlane, launcher) = self.bundles()
                guard let offlane else { return [nil] }
                var versions = [BundleVersion.onDisk(bundle: offlane)]
                if let launcher { versions.append(BundleVersion.onDisk(bundle: launcher)) }
                return versions
            },
            signed: { [weak self] done in
                guard let self else { return }
                let (offlane, launcher) = self.bundles()
                guard let offlane else { return done(false) }
                let offlaneRequirement: String? = if case .signed(let requirement) = trust { requirement } else { nil }
                // Its own: what this copy meets, when a team signed it.
                let launcherRequirement = PeerCheck.selfIsTeamSigned() ? PeerCheck.ownRequirement() : nil
                DispatchQueue.global(qos: .utility).async {
                    let valid = PeerCheck.sealIsValid(offlane, requirement: offlaneRequirement)
                        && (launcher.map { PeerCheck.sealIsValid($0, requirement: launcherRequirement) } ?? true)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { done(valid) }
                    }
                }
            })
    }

    /// Opens an app through Launch Services; what was opened is watched
    /// until it ends.
    private static func open(
        _ app: URL, _ configuration: NSWorkspace.OpenConfiguration,
        _ done: @escaping @MainActor (StartGate.Started) -> Void
    ) {
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { running, error in
            let failure = error?.localizedDescription
            let opened = running.map { RunningApp($0) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let opened {
                        done(.running(alive: { !opened.app.isTerminated }))
                    } else {
                        done(.failed(failure ?? "nothing was opened"))
                    }
                }
            }
        }
    }

    /// Carried from Launch Services' completion to the main thread.
    private struct RunningApp: @unchecked Sendable {
        let app: NSRunningApplication
        init(_ app: NSRunningApplication) { self.app = app }
    }
}
#endif
