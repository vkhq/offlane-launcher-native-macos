import Foundation

/// Starting again after Offlane.app is replaced (by brew, a new copy
/// dragged in, an update in place): a running launcher keeps the code it
/// started with, so the bundle's `CFBundleVersion` is read from its
/// `Info.plist` on disk when the Mac wakes, when the core's connection
/// drops and every minute. When it differs from the one this process
/// started with, the launcher waits until its panel is hidden, says so in
/// the unified log, opens the bundle's new copy and ends. Nothing is done
/// when either version can't be read, and each version found on disk
/// starts the new copy at most once.
@MainActor
public final class UpdateWatch {
    /// How often the bundle is looked at besides wakes and lost connections.
    public static let interval: Double = 60

    public struct Deps {
        /// The version this process started with (`Bundle.main`'s); nil for
        /// a build that isn't an app bundle, which never starts again.
        public var running: String?
        /// The version in the bundle's `Info.plist` on disk now; nil when it
        /// can't be read (part way through a replace, say).
        public var onDisk: () -> String?
        /// Whether the panel is up now, or was put away so lately that what
        /// a run asked for after hiding it (a paste) may still be going on.
        public var panelBusy: () -> Bool
        /// Opens the new copy, which ends this one once it has started.
        public var restart: (_ from: String, _ to: String) -> Void
        /// Calls `run` every `seconds` until the returned cancel is called.
        public var every: (_ seconds: Double, _ run: @escaping @MainActor () -> Void) -> () -> Void
        /// Where the line saying so goes (the unified log).
        public var log: (String) -> Void

        public init(
            running: String?, onDisk: @escaping () -> String?, panelBusy: @escaping () -> Bool,
            restart: @escaping (_ from: String, _ to: String) -> Void,
            every: @escaping (_ seconds: Double, _ run: @escaping @MainActor () -> Void) -> () -> Void,
            log: @escaping (String) -> Void = { UpdateWatch.say($0) }
        ) {
            self.running = running
            self.onDisk = onDisk
            self.panelBusy = panelBusy
            self.restart = restart
            self.every = every
            self.log = log
        }
    }

    /// Why the bundle was looked at.
    public enum Reason: Equatable, Sendable {
        case timer, wake, disconnected, panelHidden
    }

    private let deps: Deps
    private var cancelTimer: (() -> Void)?
    /// A new version found while the panel showed: started once it hides.
    public private(set) var waiting: String?
    /// The version on disk the new copy was started for.
    public private(set) var restartedFor: String?

    public init(_ deps: Deps) {
        self.deps = deps
    }

    /// Looks every minute from now on.
    public func start() {
        guard cancelTimer == nil, deps.running != nil else { return }
        cancelTimer = deps.every(Self.interval) { [weak self] in self?.check(.timer) }
    }

    public func stop() {
        cancelTimer?()
        cancelTimer = nil
    }

    /// To the unified log (`app.offlane.launcher`) and standard error, as
    /// the contract's lines go.
    public nonisolated static func say(_ line: String) {
        ContractLog.note(line)
    }

    /// The line the unified log gets as the launcher starts again.
    public static func line(from: String, to: String) -> String {
        "Offlane Launcher was updated (\(from) → \(to)); starting again."
    }

    /// Reads the bundle's version on disk and starts the new copy when it
    /// differs from this one's, once the panel is hidden.
    public func check(_ reason: Reason) {
        guard let running = deps.running, let found = deps.onDisk() else { return }
        guard found != running else {
            // Put back as it was: nothing to start.
            waiting = nil
            return
        }
        guard found != restartedFor else { return }
        if deps.panelBusy() {
            waiting = found
            return
        }
        waiting = nil
        restartedFor = found
        stop()
        deps.log(Self.line(from: running, to: found))
        deps.restart(running, found)
    }

    /// The panel was put away (and what it was doing is done): a version
    /// found while it showed is started.
    public func panelHidden() {
        guard waiting != nil else { return }
        check(.panelHidden)
    }
}

/// A bundle's `CFBundleVersion` as its `Info.plist` on disk says now (not
/// as `Bundle` read it when the process started).
public enum BundleVersion {
    public static let key = "CFBundleVersion"

    public static func onDisk(bundle: URL) -> String? {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let info = object as? [String: Any],
              let version = info[key] as? String,
              !version.isEmpty
        else { return nil }
        return version
    }
}

/// The new copy, started by the old: it waits for the old one to end
/// before it takes the hotkey, the menu bar icon and the core's screen, so
/// there are never two of either. The old one's process id comes as
/// `--after-pid <pid>`.
public enum AfterUpdate {
    public static let flag = "--after-pid"
    /// How long the new copy waits at most, then starts anyway: past the
    /// old copy's wait for a whole bundle and its `StartGate.settle`, after
    /// which the old one ends.
    public static let limit: Double = 20
    /// How often it looks.
    public static let step: Double = 0.1

    /// The old copy's process id in the new copy's arguments.
    public static func oldProcess(in arguments: [String]) -> Int32? {
        guard let at = arguments.firstIndex(of: flag), at + 1 < arguments.count else { return nil }
        return Int32(arguments[at + 1])
    }

    /// The arguments the old copy opens the new one with.
    public static func arguments(oldProcess pid: Int32) -> [String] {
        [flag, String(pid)]
    }

    /// Calls `start` once `alive` says the old copy has ended, or after
    /// `limit` seconds whatever it says; `later` calls back after a while.
    @MainActor
    public static func wait(
        for pid: Int32?, alive: @escaping (Int32) -> Bool,
        later: @escaping (_ seconds: Double, _ run: @escaping @MainActor () -> Void) -> Void,
        start: @escaping @MainActor () -> Void
    ) {
        guard let pid else { return start() }
        var waited: Double = 0
        func look() {
            if !alive(pid) || waited >= limit { return start() }
            waited += step
            later(step) { look() }
        }
        look()
    }
}
