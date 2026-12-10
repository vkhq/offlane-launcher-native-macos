#if canImport(AppKit)
import AppKit
import LauncherKit

/// Starting again after Offlane.app is replaced: the bundle on disk looked
/// at every minute, when the Mac wakes and when the core's connection
/// drops; a new version opened as a new instance once the panel is put
/// away, and this one ended. The new copy waits for this one to end
/// before it takes the hotkey and the menu bar icon (`AfterUpdate`).
@MainActor
final class Relaunch {
    /// How long after the panel is put away it still counts as busy: a run
    /// that hid it may be pasting.
    static let settle: TimeInterval = 5

    let watch: UpdateWatch
    private var lastHide: TimeInterval = -.infinity
    private var observers: [NSObjectProtocol] = []

    /// Only for an app bundle: a build run from the package has none to
    /// read and never starts again.
    static func forThisApp(panel: PanelController, link: CoreLink) -> Relaunch? {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension == "app",
              let running = Bundle.main.object(forInfoDictionaryKey: BundleVersion.key) as? String
        else { return nil }
        return Relaunch(bundle: bundle, running: running, panel: panel, link: link)
    }

    init(bundle: URL, running: String, panel: PanelController, link: CoreLink) {
        weak var relaunch: Relaunch?
        watch = UpdateWatch(UpdateWatch.Deps(
            running: running,
            onDisk: { BundleVersion.onDisk(bundle: bundle) },
            panelBusy: { [weak panel] in
                let since = ProcessInfo.processInfo.systemUptime - (relaunch?.lastHide ?? -.infinity)
                return (panel?.isShown ?? false) || since < Relaunch.settle
            },
            restart: { _, _ in Relaunch.openNewCopy(of: bundle) },
            every: { seconds, run in
                let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { _ in
                    MainActor.assumeIsolated { run() }
                }
                timer.tolerance = 5
                return { timer.invalidate() }
            }))
        relaunch = self

        panel.onHide.append { [weak self] in
            guard let self else { return }
            self.lastHide = ProcessInfo.processInfo.systemUptime
            Timer.scheduledTimer(withTimeInterval: Relaunch.settle + 0.1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.watch.panelHidden() }
            }
        }
        var wasConnected = false
        link.onStatus.append { [weak self] status in
            if case .connected = status {
                wasConnected = true
            } else if wasConnected {
                wasConnected = false
                self?.watch.check(.disconnected)
            }
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.watch.check(.wake) }
        })
        watch.start()
    }

    /// Opens the bundle's new copy as a new instance, told this one's
    /// process to wait for; once it has started, this one ends.
    static func openNewCopy(of bundle: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = AfterUpdate.arguments(oldProcess: ProcessInfo.processInfo.processIdentifier)
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, error in
            let failure = error?.localizedDescription
            Task { @MainActor in
                if let failure {
                    UpdateWatch.say("the launcher's new copy couldn't be opened: \(failure)")
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }

    /// The new copy, opened by an old one: whether the old is still running.
    static func alive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}
#endif
