import Foundation

/// When the panel hides by itself after showing a note ("Copied", "Paused 2
/// downloads"), as the reference's `laterHide.ts`: armed by a run's answer
/// that asks (`thenHide`), called off by a key press or the pointer really
/// moving, so a panel being used never goes from under the person. Kept as
/// a time due, for the driver's one timer to wake at.
public struct LaterHide: Sendable, Equatable {
    /// How long a note is seen before the panel hides: a short one, and one
    /// that takes reading (`slow`).
    public static let noteMs = 900.0
    public static let slowNoteMs = 1500.0
    /// How far the pointer must go, in points, to count as moved: a panel
    /// that changes under a still pointer can report a move of none.
    public static let movedPoints = 3.0

    /// When it hides, while armed.
    public private(set) var due: Double?
    /// Where the pointer was first seen since it was armed.
    private var from: (x: Double, y: Double)?

    public init() {}

    /// How long the note of a finished run is seen before the panel hides,
    /// or nil if it doesn't hide by itself.
    public static func delay(_ done: Contract.RunDone) -> Double? {
        if done.hide || done.thenHide != true { return nil }
        return done.slow == true ? slowNoteMs : noteMs
    }

    public var armed: Bool { due != nil }

    /// Hides `ms` after `now`, in place of any hiding already due.
    public mutating func arm(_ ms: Double, at now: Double) {
        cancel()
        due = now + ms
    }

    /// Called off: the panel is hiding anyway, or the person acted.
    public mutating func cancel() {
        due = nil
        from = nil
    }

    /// A key was pressed.
    public mutating func key() { cancel() }

    /// The pointer is at (x, y) on the screen: once it has really moved, it
    /// calls the hiding off.
    public mutating func pointer(x: Double, y: Double) {
        guard due != nil else { return }
        guard let from else {
            self.from = (x, y)
            return
        }
        if ((x - from.x) * (x - from.x) + (y - from.y) * (y - from.y)).squareRoot() >= Self.movedPoints { cancel() }
    }

    /// Whether it is time to hide; if so it is no longer armed.
    public mutating func fire(at now: Double) -> Bool {
        guard let due, now >= due else { return false }
        cancel()
        return true
    }

    public static func == (a: LaterHide, b: LaterHide) -> Bool {
        a.due == b.due && a.from?.x == b.from?.x && a.from?.y == b.from?.y
    }
}
