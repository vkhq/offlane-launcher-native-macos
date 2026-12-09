import Foundation

/// Work Sessions as the menu bar draws them: the countdown beside the icon,
/// what the tooltip says, the lines of its menu, and the links that run the
/// session's commands. What a session is, what it keeps away and how its
/// time is counted are the core's; these are the reference's words for it
/// (`workSessions.ts`, `trayMenu.ts`), checked against it (`keys.json`).
public enum WorkSession {
    /// The longest goal and list name the core keeps.
    static let maxGoal = 120
    static let maxListName = 60

    /// What the menu runs of a session, other than ending it.
    public enum Command: String, Hashable, Sendable, CaseIterable {
        case view, `break`, resume
    }

    /// The links that run the session's commands, as any link to an item is
    /// run (`launcher.deepLink`).
    public static func link(_ command: Command) -> String {
        switch command {
        case .view: "offlane://run/command:work-session"
        case .break: "offlane://run/command:work-session-break"
        case .resume: "offlane://run/command:work-session-resume"
        }
    }

    public static let endLink = "offlane://run/command:end-work-session"

    private static func isTime(_ value: Double) -> Bool { value.isFinite && value >= 0 }

    /// The session under way as the core said it, if the menu bar can draw
    /// it: its words cut to the core's own longest, its times numbers. Nil
    /// for anything else, so nothing is drawn of it.
    public static func line(_ given: Contract.WorkSessionLine?) -> Contract.WorkSessionLine? {
        guard let given, !given.goal.isEmpty, isTime(given.until), isTime(given.endsAt), isTime(given.left)
        else { return nil }
        return Contract.WorkSessionLine(
            goal: cut(given.goal, maxGoal), list: cut(given.list, maxListName), onBreak: given.onBreak,
            until: given.until, endsAt: given.endsAt, left: given.left)
    }

    /// String.slice: the first `most` UTF-16 units, as the page cuts.
    static func cut(_ text: String, _ most: Int) -> String {
        guard text.utf16.count > most else { return text }
        return String(decoding: Array(text.utf16.prefix(most)), as: UTF16.self)
    }

    /// The countdown beside the icon: the time to the end of the session,
    /// or of the break while on one, which says so.
    public static func countdown(_ line: Contract.WorkSessionLine, now: Double) -> String {
        let left = writeLeft(line.until - now)
        return line.onBreak ? "Break \(left)" : left
    }

    /// What the icon says of the session to the pointer and to VoiceOver,
    /// which can't see that the countdown is a session's.
    public static func toolTip(_ line: Contract.WorkSessionLine, now: Double) -> String {
        let left = writeKept(max(0, line.until - now))
        return line.onBreak ? "On a Break, \(left) left" : "Work Session, \(left) left"
    }

    /// The line under the goal in the menu: on a break, or the work left
    /// and what is kept away.
    public static func menuDetail(_ line: Contract.WorkSessionLine) -> String {
        if line.onBreak { return "On a break" }
        let left = "\(writeKept(line.left)) left"
        return line.list.isEmpty ? left : "\(left), keeping away \(line.list)"
    }

    /// Whether ending it now ends it early, so the person is asked first.
    public static func endsEarly(_ line: Contract.WorkSessionLine) -> Bool { line.left > 0 }

    /// What the person is asked before a session with work left is ended:
    /// the first button ends it; the second, which ↵ and Esc press, keeps it.
    public struct Question: Equatable, Sendable {
        public var message: String
        public var detail: String
        public var buttons: [String]
    }

    public static func endEarlyQuestion(_ line: Contract.WorkSessionLine) -> Question {
        Question(
            message: "End the work session early?",
            detail: "\(writeKept(line.left)) left of: \(line.goal)",
            buttons: ["End Session", "Keep Working"])
    }

    /// A timer's time left: h:mm:ss or m:ss, a part of a second counted as
    /// one, so 0:00 is when it ends (the core's writeLeft).
    public static func writeLeft(_ ms: Double) -> String {
        let total = ms.isFinite ? max(0, Int((ms / 1000).rounded(.up))) : 0
        let hours = total / 3600, minutes = total / 60 % 60, seconds = total % 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(seconds))" : "\(minutes):\(two(seconds))"
    }

    /// A length kept: "1 h 5 min", "25 min", or "under a minute" (the core's
    /// writeKept).
    public static func writeKept(_ ms: Double) -> String {
        let minutes = ms.isFinite ? Int((ms / 60_000).rounded(.down)) : 0
        if minutes < 1 { return "under a minute" }
        let hours = minutes / 60, rest = minutes % 60
        return [hours > 0 ? "\(hours) h" : nil, rest > 0 ? "\(rest) min" : nil].compactMap { $0 }.joined(separator: " ")
    }
}

extension MenuBarMenu {
    /// What is said beside the icon, before the sign: a note while there is
    /// one, else the countdown of a work session under way and the time
    /// left of the next timer, in that order. Empty for nothing.
    public static func besideIcon(
        said: String?, session: Contract.WorkSessionLine?, timerEnds: Double?, now: Double
    ) -> String {
        if let said { return said }
        return [
            session.map { WorkSession.countdown($0, now: now) },
            timerEnds.map { WorkSession.writeLeft($0 - now) },
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ")
    }

    /// The tooltip with the work session under way, if any.
    public static func toolTip(micsMuted: Bool, session: Contract.WorkSessionLine?, now: Double) -> String {
        let parts = [micsMuted ? "Microphones Muted" : nil, session.map { WorkSession.toolTip($0, now: now) }]
            .compactMap { $0 }
        return parts.isEmpty ? productName : "\(productName): \(parts.joined(separator: ", "))"
    }
}
