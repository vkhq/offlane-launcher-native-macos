import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What macOS says at one moment about the mouse: which buttons are down
/// (bit 0 is the left) and the drag pasteboard's change count, which rises
/// as a drag begins anywhere.
public struct DragLook: Sendable, Equatable {
    public var buttons: Int
    public var dragCount: Int

    public init(buttons: Int, dragCount: Int) {
        self.buttons = buttons
        self.dragCount = dragCount
    }
}

/// Whether the panel, having just lost the keys, should stay for a drag
/// begun in another app, worked out a look at a time (the reference's
/// `dragPhase.ts`).
public struct DragPhase: Sendable {
    public enum Step: String, Sendable, Equatable {
        /// The button is down, and it may yet be a drag.
        case wait
        /// Something is being dragged.
        case dragging
        /// It was, and has been let go of, somewhere.
        case ended
        /// It was only a click, or text being selected.
        case hide
    }

    private static let left = 1
    private let atBlur: DragLook
    private var dragging = false
    private var over: Step?

    public init(atBlur: DragLook) {
        self.atBlur = atBlur
        // Nothing is held: another app came forward, as with ⌘Tab.
        if atBlur.buttons & Self.left == 0 { over = .hide }
    }

    /// What to do now. Once it has ended, or it is to hide, that stands.
    public mutating func look(_ now: DragLook) -> Step {
        if let over { return over }
        if now.dragCount != atBlur.dragCount { dragging = true }
        if now.buttons & Self.left != 0 { return dragging ? .dragging : .wait }
        let end: Step = dragging ? .ended : .hide
        over = end
        return end
    }
}

/// Follows one press from when the panel lost the keys: whether it stays
/// for now.
public struct DragWatch: Sendable {
    /// How often a drag is looked at, and for how long at most (ms).
    public static let tickMs = 50.0
    public static let limitMs = 60_000.0
    /// How long after a drag has ended its drop may still be on its way (ms).
    public static let dropGraceMs = 300.0

    public enum Decision: Sendable, Equatable { case stay, hide }

    private var phase: DragPhase
    private var endedAt: Double?

    public init(atBlur: DragLook) {
        phase = DragPhase(atBlur: atBlur)
    }

    /// `ms` is the time since the panel lost the keys.
    public mutating func tick(_ now: DragLook, ms: Double) -> Decision {
        let step = phase.look(now)
        if step == .hide { return .hide }
        guard step == .ended else { return .stay }
        let ended = endedAt ?? ms
        endedAt = ended
        // A drop on the panel gives it the keys, which ends this.
        return ms - ended >= Self.dropGraceMs ? .hide : .stay
    }
}

/// Files dragged out of the panel (the reference's `dragOut` in
/// `window.ts`): while the drag lasts the panel stays, whoever has the keys;
/// once it ends, a drop back on the panel gives it the keys again, and one
/// anywhere else hides it (unless it is kept open), after the drop has had
/// time to reach the app it was let go of in.
public enum DragOutRules {
    /// How far the pointer must go with the button down before a row is
    /// dragged rather than clicked (points).
    public static let startPoints = 4.0

    public enum Ended: Sendable, Equatable {
        /// Back in the panel: it takes the keys.
        case focus
        /// It stays where it is (kept open).
        case stay
        /// It hides, `DragWatch.dropGraceMs` later.
        case hide
    }

    /// Whether the pointer has gone far enough from where it went down.
    public static func started(from: CGPoint, to: CGPoint) -> Bool {
        let dx = to.x - from.x
        let dy = to.y - from.y
        return (dx * dx + dy * dy).squareRoot() >= startPoints
    }

    /// The drag ended with the pointer at `point`, the panel's frame
    /// `frame` (both in screen points; the far edges outside, as the
    /// reference's bounds check).
    public static func ended(at point: CGPoint, panel frame: CGRect, keptOpen: Bool) -> Ended {
        let inside = point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y < frame.maxY
        if inside { return .focus }
        return keptOpen ? .stay : .hide
    }
}
