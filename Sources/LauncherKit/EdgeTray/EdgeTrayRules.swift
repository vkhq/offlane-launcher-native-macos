import Foundation

/// The Top-Edge Tray (the reference's `edgeTray.ts`): files dragged to the
/// top centre of a display (the notch, or the same place on a display
/// without one) are let go of in a tray that opens there, and held until
/// the person drags them out, opens, shares or sends them, or clears them.
/// The core keeps what the tray holds and says where each display's hot
/// zone and tray are (`launcher.edgeTray.zones`); the screen watches for
/// the drag, draws the tray and tells the core what was dropped and done.
/// What is worked out here is when the tray opens and closes, what its keys
/// do, and which dropped paths are taken.
public enum EdgeTrayRules {
    /// The most files dropped at once.
    public static let maxDrop = 100
    /// As long as a path macOS allows.
    static let maxPath = 1024

    /// A whole path on this Mac: from the root, within what macOS allows,
    /// and with nothing in it that no file's name has.
    public static func isTrayPath(_ path: String) -> Bool {
        !path.isEmpty && path.utf16.count <= maxPath && path.hasPrefix("/") && !path.contains("\0")
            && !path.split(separator: "/", omittingEmptySubsequences: false).contains("..")
    }

    /// The paths let go of on the tray: whole paths only, each once, and
    /// not too many. Nil for anything else, and for none at all.
    public static func droppedPaths(_ paths: [String]) -> [String]? {
        guard !paths.isEmpty, paths.count <= maxDrop, paths.allSatisfy(isTrayPath) else { return nil }
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    /// What a key does while the tray has the keys: ↑ and ↓ move, ↵ opens,
    /// ⌫ takes the row out, Esc closes. Nil for any other key.
    public enum Key: String, Sendable, Equatable {
        case up, down, open, remove, hide
    }

    public static func key(_ name: String) -> Key? {
        switch name {
        case "ArrowUp": .up
        case "ArrowDown": .down
        case "Enter": .open
        case "Backspace", "Delete": .remove
        case "Escape": .hide
        default: nil
        }
    }

    /// Whether a point is in a place: its top and left edges in, the
    /// others out, as with the pixels it covers.
    public static func isIn(_ point: OverlayRules.Point, _ rect: OverlayRules.Rect) -> Bool {
        point.x >= rect.x && point.x < rect.x + rect.width && point.y >= rect.y && point.y < rect.y + rect.height
    }

    /// How often the drag is looked at: often while a button is down or
    /// the tray shows, seldom otherwise.
    public static let tickMs = 50.0
    public static let idleTickMs = 200.0
    /// How long the pointer rests on the hot zone, with no drag, before a
    /// tray that holds files opens.
    public static let hoverMs = 400.0
    /// How long the pointer is away from the tray and its zone before it
    /// closes.
    public static let leaveMs = 700.0

    /// How many files, in words: "1 File", "3 Files".
    public static func count(_ count: Int) -> String { "\(count) \(count == 1 ? "File" : "Files")" }

    /// A row in words, for VoiceOver.
    public static func rowLabel(_ entry: Contract.EdgeTrayEntry) -> String { entry.name }
}

/// What the tray's watch sees at one moment.
public struct TrayLook: Sendable, Equatable {
    /// Since the watch began.
    public var ms: Double
    /// Which buttons are down; bit 0 is the left.
    public var buttons: Int
    /// Rises as a drag begins, anywhere.
    public var dragCount: Int
    public var pointer: OverlayRules.Point
    /// The hot zone of the display the pointer is on.
    public var zone: OverlayRules.Rect
    /// Where the tray is, while it shows.
    public var tray: OverlayRules.Rect?
    /// How many files it holds.
    public var count: Int
    /// Something keeps it open, whatever the pointer does: its menu, a
    /// drag out of it, or the keys it has.
    public var held: Bool

    public init(
        ms: Double, buttons: Int, dragCount: Int, pointer: OverlayRules.Point, zone: OverlayRules.Rect,
        tray: OverlayRules.Rect?, count: Int, held: Bool
    ) {
        self.ms = ms
        self.buttons = buttons
        self.dragCount = dragCount
        self.pointer = pointer
        self.zone = zone
        self.tray = tray
        self.count = count
        self.held = held
    }
}

/// When the tray opens and closes, a look at a time. A drag is a press of
/// the left button during which macOS began a drag: dragging a window or
/// selecting text begins none. A drag that reaches the hot zone opens the
/// tray; so does the pointer resting there, with no button down, while it
/// holds files. It closes once the pointer has been away from it and its
/// zone for a moment, unless something holds it open.
public struct EdgeTrayWatch: Sendable {
    public enum Step: String, Sendable, Equatable {
        case open, close
    }

    /// How many drags macOS had begun when the left button was last up.
    private var countUp: Int?
    /// How many it had begun as this press began.
    private var countAtPress: Int?
    private var zoneSince: Double?
    private var awaySince: Double?
    /// Whether a drag is under way now: as of the last look.
    public private(set) var dragging = false

    public init() {}

    public mutating func look(_ now: TrayLook) -> Step? {
        let down = now.buttons & 1 != 0
        if down {
            // The press began between two looks: the count it began at is
            // the one seen last with the button up, as a drag may have
            // begun since.
            if countAtPress == nil { countAtPress = countUp ?? now.dragCount }
            dragging = now.dragCount != countAtPress
        } else {
            countUp = now.dragCount
            countAtPress = nil
            dragging = false
        }
        let inZone = EdgeTrayRules.isIn(now.pointer, now.zone)
        guard let tray = now.tray else {
            awaySince = nil
            if dragging && inZone { return opened() }
            if !down && inZone && now.count > 0 {
                if zoneSince == nil { zoneSince = now.ms }
                if let since = zoneSince, now.ms - since >= EdgeTrayRules.hoverMs { return opened() }
            } else {
                zoneSince = nil
            }
            return nil
        }
        if now.held || inZone || EdgeTrayRules.isIn(now.pointer, tray) {
            awaySince = nil
            return nil
        }
        if awaySince == nil { awaySince = now.ms }
        if let since = awaySince, now.ms - since < EdgeTrayRules.leaveMs { return nil }
        awaySince = nil
        return .close
    }

    /// Whether a look is counting time (the pointer resting on the zone,
    /// or away from an open tray), which only further looks can finish.
    public var isWatching: Bool { zoneSince != nil || awaySince != nil || dragging }

    /// How long until the next look: soon while anything may happen.
    public func nextTick(buttons: Int, tray: OverlayRules.Rect?, pointer: OverlayRules.Point, zone: OverlayRules.Rect) -> Double {
        let near = pointer.y < zone.y + zone.height * 2
        return tray != nil || buttons & 1 != 0 || near ? EdgeTrayRules.tickMs : EdgeTrayRules.idleTickMs
    }

    private mutating func opened() -> Step {
        zoneSince = nil
        awaySince = nil
        return .open
    }
}
