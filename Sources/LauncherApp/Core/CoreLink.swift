#if canImport(AppKit)
import Foundation
import LauncherKit
import Observation

/// The app's side of its connection to the core: its status on the main
/// thread for the panel and the menu, and the core's events and refetches
/// handed to whoever shows what they change.
@MainActor
@Observable
final class CoreLink {
    let connection: CoreConnection
    private(set) var status: CoreConnection.Status = .connecting
    @ObservationIgnored var onStatus: [(CoreConnection.Status) -> Void] = []
    @ObservationIgnored var onRefetch: [(CoreConnection.Refetch) -> Void] = []
    /// The core's events, by topic, with their data.
    @ObservationIgnored var onEvent: [(String, JSONValue) -> Void] = []
    @ObservationIgnored private var watching: Task<Void, Never>?

    init(_ connection: CoreConnection) {
        self.connection = connection
        let updates = connection.updates
        watching = Task { [weak self] in
            for await update in updates {
                guard let self else { return }
                self.take(update)
            }
        }
    }

    /// The real core: its socket found by its rule, checked as Offlane's
    /// own code (or, for a development build given the development secret,
    /// as this user's), started from the containing Offlane.app when
    /// nothing answers, once that bundle is whole (`BundleGates`).
    static func toCore() -> CoreLink {
        let (trust, hello) = CoreTrust.forThisLauncher()
        let connection = CoreConnector.connection(
            trust: trust, hello: hello,
            startCore: {
                await MainActor.run {
                    guard ContainingApp.offlaneApp(launcherBundle: Bundle.main.bundleURL.path) != nil else {
                        return NSLog("Offlane Launcher: not inside Offlane.app, so the core isn't started from here")
                    }
                    BundleGates.shared.core.request()
                }
            })
        return CoreLink(connection)
    }

    /// A fake core in this process, for fixture mode.
    static func toFake(_ core: FakeCore) -> CoreLink {
        CoreLink(CoreConnection(connect: { await core.connectInMemory() }, hello: CoreHello()))
    }

    func start() {
        let connection = connection
        Task { await connection.start() }
    }

    func stop() async {
        await connection.stop()
        watching?.cancel()
    }

    /// Whether the rows shown are to be dimmed: the core was reached, or
    /// tried, and isn't there now.
    var isAway: Bool {
        switch status {
        case .connected, .connecting: false
        case .reconnecting, .refused, .stopped: true
        }
    }

    /// For the menu: how the connection is.
    var statusLine: String {
        switch status {
        case .connecting: "Connecting to Offlane…"
        case .connected: "Connected to Offlane"
        case .reconnecting: CoreAway.note
        case .refused: "Offlane's background process wasn't recognised"
        case .stopped: "Not connected to Offlane"
        }
    }

    private func take(_ update: CoreConnection.Update) {
        switch update {
        case .status(let new):
            status = new
            if case .refused(let why) = new { NSLog("Offlane Launcher: \(why)") }
            for call in onStatus { call(new) }
        case .refetch(let why):
            for call in onRefetch { call(why) }
        case .event(let topic, let data):
            for call in onEvent { call(topic, data) }
        }
    }
}
#endif
