import Foundation

/// Starting something from Offlane's bundle (the core, Offlane itself, the
/// launcher's own new copy) only once the bundle is whole: while Homebrew
/// or an update is replacing it, a program started from it can be half old
/// and half new, and macOS may end what was started as the new bundle is
/// put in place.
///
/// Whole means the bundles' `CFBundleVersion`s (Offlane.app's and the
/// launcher's) read the same, with neither missing, at every look for
/// `hold` seconds in a row, looked at every `tick` seconds, and the
/// signature valid at the end of that time. A bundle that isn't whole
/// within `limit` seconds isn't started from. What was started and has
/// ended within `settle` seconds is tried again from a whole bundle, up to
/// `tries` times in all; then the gate says why once and waits for `again`
/// (the next hotkey, menu bar click or lost connection).
@MainActor
public final class StartGate {
    public static let tick: Double = 0.5
    public static let hold: Double = 3
    public static let limit: Double = 60
    public static let settle: Double = 10
    public static let tries = 3

    /// What a start came to.
    public enum Started {
        /// It was started; `alive` says whether it is still there.
        case running(alive: @MainActor () -> Bool)
        /// It couldn't be started, and why.
        case failed(String)
    }

    public struct Deps {
        /// Seconds from any fixed point.
        public var now: () -> Double
        /// Calls `run` after `seconds`.
        public var later: (_ seconds: Double, _ run: @escaping @MainActor () -> Void) -> Void
        /// The bundles' versions on disk now (nil for one that can't be read).
        public var versions: () -> [String?]
        /// Whether the bundles' signatures are valid now; answers through
        /// `done` (the check reads the whole bundle, so it may be slow).
        public var signed: (_ done: @escaping @MainActor (Bool) -> Void) -> Void
        /// Where the lines saying what it does go.
        public var log: (String) -> Void

        public init(
            now: @escaping () -> Double,
            later: @escaping (_ seconds: Double, _ run: @escaping @MainActor () -> Void) -> Void,
            versions: @escaping () -> [String?],
            signed: @escaping (_ done: @escaping @MainActor (Bool) -> Void) -> Void,
            log: @escaping (String) -> Void = { UpdateWatch.say($0) }
        ) {
            self.now = now
            self.later = later
            self.versions = versions
            self.signed = signed
            self.log = log
        }
    }

    public enum Phase: Equatable, Sendable {
        /// Nothing asked for.
        case idle
        /// Waiting for a whole bundle, before try `attempt` (1-based).
        case waiting(attempt: Int)
        /// Started, and watched until `settle` seconds have passed.
        case watching(attempt: Int)
        /// It gave up; `again` starts it over.
        case parked
    }

    /// What is started, in the log's words ("the core").
    public let name: String
    private let deps: Deps
    private let start: @MainActor (_ done: @escaping @MainActor (Started) -> Void) -> Void
    public private(set) var phase: Phase = .idle
    /// Called when what was started is still there `settle` seconds on.
    public var onStayed: (@MainActor () -> Void)?
    /// Bumped whenever a run starts over, so callbacks of an older run are dropped.
    private var run = 0

    public init(
        _ name: String, deps: Deps,
        start: @escaping @MainActor (_ done: @escaping @MainActor (Started) -> Void) -> Void
    ) {
        self.name = name
        self.deps = deps
        self.start = start
    }

    /// Starts it once the bundle is whole, unless that is under way already.
    public func request() {
        switch phase {
        case .idle, .parked: begin()
        case .waiting, .watching: break
        }
    }

    /// The next hotkey, menu bar click or lost connection: a gate that gave
    /// up tries again; otherwise nothing.
    public func again() {
        guard phase == .parked else { return }
        deps.log("trying again to start \(name)")
        begin()
    }

    private func begin() {
        run += 1
        wait(attempt: 1)
    }

    // MARK: Waiting for a whole bundle

    private func wait(attempt: Int) {
        phase = .waiting(attempt: attempt)
        deps.log("waiting for a whole bundle before starting \(name) (try \(attempt) of \(Self.tries))")
        let began = deps.now()
        look(attempt: attempt, began: began, since: nil, seen: nil, run: run)
    }

    /// One look: `since` is when the versions last changed to `seen`.
    private func look(attempt: Int, began: Double, since: Double?, seen: [String?]?, run: Int) {
        guard run == self.run else { return }
        let now = deps.now()
        let versions = deps.versions()
        let whole = !versions.isEmpty && versions.allSatisfy { $0 != nil }
        var since = since
        if !whole || versions != seen { since = whole ? now : nil }
        if let since, now - since >= Self.hold - 1e-9 {
            deps.signed { [weak self] valid in
                guard let self, run == self.run else { return }
                // The versions may have moved while the signature was read.
                if valid, self.deps.versions() == versions {
                    self.deps.log("the bundle is whole (\(Self.describe(versions))); starting \(self.name)")
                    self.launch(attempt: attempt, run: run)
                } else {
                    if !valid { self.deps.log("the bundle's signature isn't valid yet; still waiting to start \(self.name)") }
                    self.next(attempt: attempt, began: began, since: nil, seen: nil, run: run)
                }
            }
            return
        }
        next(attempt: attempt, began: began, since: since, seen: versions, run: run)
    }

    private func next(attempt: Int, began: Double, since: Double?, seen: [String?]?, run: Int) {
        if deps.now() - began >= Self.limit - 1e-9 {
            park("the bundle wasn't whole within \(Int(Self.limit)) s")
            return
        }
        deps.later(Self.tick) { [weak self] in
            self?.look(attempt: attempt, began: began, since: since, seen: seen, run: run)
        }
    }

    // MARK: Starting and watching

    private func launch(attempt: Int, run: Int) {
        phase = .watching(attempt: attempt)
        start { [weak self] started in
            guard let self, run == self.run else { return }
            switch started {
            case .failed(let why):
                self.ended(attempt: attempt, why: "it couldn't be started: \(why)")
            case .running(let alive):
                self.watch(attempt: attempt, alive: alive, from: self.deps.now(), run: run)
            }
        }
    }

    private func watch(attempt: Int, alive: @escaping @MainActor () -> Bool, from: Double, run: Int) {
        guard run == self.run else { return }
        guard alive() else {
            ended(attempt: attempt, why: "it ended within \(Int(Self.settle)) s of starting")
            return
        }
        if deps.now() - from >= Self.settle - 1e-9 {
            phase = .idle
            onStayed?()
            return
        }
        deps.later(Self.tick) { [weak self] in
            self?.watch(attempt: attempt, alive: alive, from: from, run: run)
        }
    }

    private func ended(attempt: Int, why: String) {
        if attempt < Self.tries {
            deps.log("\(name) didn't stay up (\(why)); trying again")
            wait(attempt: attempt + 1)
        } else {
            park("\(why), \(Self.tries) times")
        }
    }

    private func park(_ why: String) {
        phase = .parked
        deps.log("\(name) wasn't started: \(why); trying again at the next hotkey, menu bar click or lost connection")
    }

    private static func describe(_ versions: [String?]) -> String {
        versions.map { $0 ?? "?" }.joined(separator: ", ")
    }
}
