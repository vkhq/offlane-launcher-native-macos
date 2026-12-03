/// How long a destructive action waits for its second ↵. Whether an action
/// asks twice, and whether the second ↵ came in time, are the core's to
/// decide (it answers a run with `confirm`); the launcher only shows "Press
/// ↵ Again" for as long as the core waits, and puts it away after.
public struct ConfirmWindow: Sendable, Equatable {
    /// The time unless the person chose longer.
    public static let defaultMs = 2000
    /// The times the person may choose, in Settings.
    public static let choices = [2000, 5000]

    /// How long it waits now.
    public private(set) var ms: Int = Self.defaultMs
    /// The action waiting for its second ↵, and since when.
    public private(set) var waiting: (action: String, since: Double)?

    public init(ms: Int = Self.defaultMs) {
        take(ms: ms)
    }

    /// Takes the person's choice from the core; anything but one of
    /// `choices` is not.
    public mutating func take(ms: Int) {
        if Self.choices.contains(ms) { self.ms = ms }
    }

    /// The core asked for `action` again: shown as waiting from `now`, in
    /// place of anything before. Asked again for the action already
    /// waiting, it keeps its time, as the reference's timer does.
    public mutating func ask(_ action: String, at now: Double) {
        if let waiting, waiting.action == action, waitingAction(at: now) != nil { return }
        waiting = (action, now)
    }

    /// The action waiting at `now`, if its time hasn't run out.
    public func waitingAction(at now: Double) -> String? {
        guard let waiting, now - waiting.since < Double(ms) else { return nil }
        return waiting.action
    }

    /// When the waiting runs out, to put "Press ↵ Again" away then.
    public var endsAt: Double? { waiting.map { $0.since + Double(ms) } }

    /// The run was answered otherwise, the panel closed, or it hid.
    public mutating func clear() { waiting = nil }

    public static func == (a: ConfirmWindow, b: ConfirmWindow) -> Bool {
        a.ms == b.ms && a.waiting?.action == b.waiting?.action && a.waiting?.since == b.waiting?.since
    }
}
