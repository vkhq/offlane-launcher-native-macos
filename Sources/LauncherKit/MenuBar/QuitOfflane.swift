import Foundation

/// Quitting Offlane from the menu bar: the core is asked to stop
/// (`core.quit`); if work would stop with it, the person is asked first,
/// Cancel being the default, and only Quit asks again with `force`. The
/// core says `core:quitting` before it stops, and the launcher quits with
/// it. Whether anything is running is the core's to say.
public enum QuitOfflane {
    public static let title = "Quit Offlane"

    /// What the menu's question says.
    public struct Question: Equatable, Sendable {
        public var message: String
        public var detail: String
        /// Cancel, the default, then Quit.
        public var buttons: [String]
    }

    public static func question(jobs: Int, downloads: Int) -> Question {
        Question(message: "Quit Offlane?", detail: stops(jobs: jobs, downloads: downloads), buttons: ["Cancel", "Quit"])
    }

    /// "2 jobs and 1 download will stop."
    public static func stops(jobs: Int, downloads: Int) -> String {
        func count(_ n: Int, _ one: String) -> String? { n > 0 ? "\(n) \(one)\(n == 1 ? "" : "s")" : nil }
        let parts = [count(jobs, "job"), count(downloads, "download")].compactMap { $0 }
        guard !parts.isEmpty else { return "What Offlane is doing will stop." }
        return "\(parts.joined(separator: " and ")) will stop."
    }

    /// How a quit asked for went.
    public enum Outcome: Equatable, Sendable {
        /// The core is stopping (`core:quitting` follows).
        case stopped
        /// The person kept it running.
        case cancelled
    }

    /// Asks the core to quit; with work running, `confirm` is asked the
    /// question first, and only a yes forces it. A failed call throws.
    @MainActor
    public static func quit(
        _ core: any CoreCaller, confirm: @MainActor (Question) async -> Bool
    ) async throws -> Outcome {
        let answer = try await core.call(Contract.Methods.CoreQuit.self, Contract.CoreQuitParams())
        if answer.stopped { return .stopped }
        let question = question(jobs: whole(answer.jobs), downloads: whole(answer.downloads))
        guard await confirm(question) else { return .cancelled }
        let forced = try await core.call(Contract.Methods.CoreQuit.self, Contract.CoreQuitParams(force: true))
        return forced.stopped ? .stopped : .cancelled
    }

    private static func whole(_ value: Double?) -> Int {
        guard let value, value.isFinite, value > 0 else { return 0 }
        return Int(value.rounded())
    }
}
