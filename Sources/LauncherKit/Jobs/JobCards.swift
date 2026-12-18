import Foundation

/// The runs started from the launcher (`launcher:jobs`), as the cards under
/// the search field show them: each its picture of how it stands, its title
/// and line, and its buttons, the first being what ↵ does. Read the way the
/// Electron launcher's `JobCards.tsx` reads the core's `quickJobs.ts`; what
/// a button does is the core's (`launcher.jobAction`).
public enum JobCards {
    public typealias Job = Contract.QuickJob
    public typealias Action = Contract.QuickJobAction

    /// What can be done to it now, the first being what ↵ does
    /// (`quickJobActions`).
    public static func actions(_ job: Job) -> [Action] {
        let again: [Action] = job.retry == true ? [.retry] : []
        switch job.state {
        case .running:
            return [.background, .cancel]
        case .failed:
            return again + [.settings, .dismiss]
        default:
            break
        }
        let made = Int(job.made)
        if job.copies == true, made > 0 {
            return made == 1 ? [.copy, .reveal, .open] + again + [.dismiss] : [.copy, .reveal] + again + [.dismiss]
        }
        switch made {
        case 0: return again + [.dismiss]
        case 1: return [.reveal, .open] + again + [.dismiss]
        default: return [.reveal] + again + [.dismiss]
        }
    }

    /// A button's words (`quickJobTitles`).
    public static func title(_ action: Action) -> String {
        switch action {
        case .cancel: "Cancel"
        case .background: "Run in Background"
        case .reveal: "Show in Finder"
        case .open: "Open"
        case .dismiss: "Dismiss"
        case .retry: "Try Again"
        case .settings: "Change Settings"
        case .copy: "Copy"
        case .session: "Open in History"
        default: action.rawValue
        }
    }

    /// What the bar says of runs under way, when it has no note:
    /// "2 running · 45%", or "2 running" while one can't tell
    /// (`runningSummary`); nil when none is.
    public static func runningSummary(_ jobs: [Job]) -> String? {
        let running = jobs.filter { $0.state == .running }
        guard !running.isEmpty else { return nil }
        let known = running.compactMap(\.progress)
        guard known.count == running.count else { return "\(running.count) running" }
        let percent = (known.reduce(0, +) / Double(known.count)).rounded(.toNearestOrAwayFromZero)
        return "\(running.count) running · \(Int(percent))%"
    }

    /// What VoiceOver is told as runs change: that one started, or ended,
    /// once each, never each step of its progress (`jobAnnouncement`).
    public struct Announcer: Sendable {
        private var told: [String: String] = [:]

        public init() {}

        public mutating func say(_ jobs: [Job]) -> String? {
            var said: [String] = []
            for job in jobs.reversed() where told[job.id] != job.state.rawValue {
                told[job.id] = job.state.rawValue
                said.append(job.state == .running ? "Started: \(job.title)" : job.title)
            }
            let now = Set(jobs.map(\.id))
            told = told.filter { now.contains($0.key) }
            return said.isEmpty ? nil : said.joined(separator: ". ")
        }
    }

    /// Where the keys are among the cards: a card, and which of its
    /// buttons. ←/→ go between a card's buttons, ↑/↓ between cards; off
    /// the top or bottom, back to the search field.
    public struct Focus: Equatable, Sendable {
        public var job: String
        public var button: Int

        public init(job: String, button: Int = 0) {
            self.job = job
            self.button = button
        }
    }

    /// A key on the cards, and where the keys go then: a card's button, or
    /// the field (nil).
    public enum Move: Sendable {
        case left, right, up, down
    }

    public static func move(_ move: Move, from focus: Focus, in jobs: [Job]) -> Focus? {
        guard let at = jobs.firstIndex(where: { $0.id == focus.job }) else { return nil }
        let count = actions(jobs[at]).count
        switch move {
        case .left: return Focus(job: focus.job, button: max(0, min(focus.button, count - 1) - 1))
        case .right: return Focus(job: focus.job, button: min(count - 1, focus.button + 1))
        case .up: return at > 0 ? Focus(job: jobs[at - 1].id) : nil
        case .down: return at + 1 < jobs.count ? Focus(job: jobs[at + 1].id) : nil
        }
    }

    /// The keys as a card's buttons change: they stay on the button they
    /// are on while the card still has it (wherever it moved to among
    /// them); as that button goes (the run ended, started over or was
    /// tried again, or the card went) they go to the search field (nil),
    /// never on to its new main button, where one ↵ after a run would
    /// press Copy.
    public static func kept(_ focus: Focus?, was: [Job], now jobs: [Job]) -> Focus? {
        guard let focus, let job = jobs.first(where: { $0.id == focus.job }),
              let before = was.first(where: { $0.id == focus.job }).map(actions),
              before.indices.contains(focus.button)
        else { return nil }
        return actions(job).firstIndex(of: before[focus.button]).map { Focus(job: focus.job, button: $0) }
    }

    /// Whether the cards' stack goes back to its top as its cards change
    /// from `before` to `now`: as a new card comes, unless the keys are in
    /// the stack, so the button with them stays in sight (`stackToTop`).
    public static func stackToTop(before: Set<String>, now: [String], keysIn: Bool) -> Bool {
        !keysIn && now.contains { !before.contains($0) }
    }

    /// What the bar says while the keys are on a card's button: what ↵
    /// does there, in place of the selected row's actions; nil while no
    /// button has them.
    public static func footerEntry(_ focus: Focus?, in jobs: [Job]) -> FooterShown.Entry? {
        guard let focus, let job = jobs.first(where: { $0.id == focus.job }) else { return nil }
        let all = actions(job)
        guard all.indices.contains(focus.button) else { return nil }
        return FooterShown.Entry(label: title(all[focus.button]), keys: ["↵"])
    }
}
