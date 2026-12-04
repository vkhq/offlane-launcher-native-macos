import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the panel goes on a display (the reference's `window.ts` and
/// `size.ts`). Rects are in AppKit's screen space: y grows upwards.
public enum PanelPlacement {
    /// How far down the work area the panel's top sits.
    public static let topShare = 0.22

    /// The panel's height (the design's 474 pt) on a work area this tall: less only
    /// where it wouldn't fit.
    public static func height(workAreaHeight: Double) -> Double {
        min(Double(Design.Size.panelHeight), (workAreaHeight * Tokens.Panel.maxShare).rounded(.down))
    }

    /// The panel's frame on a display whose work area (visible frame) is
    /// `area`: centred, its top 22% of the way down, rounded as the
    /// reference rounds.
    public static func frame(in area: CGRect) -> CGRect {
        let width = Double(Design.Size.panelWidth)
        let height = height(workAreaHeight: area.height)
        let x = jsRound(area.minX + (area.width - width) / 2)
        let top = area.maxY - jsRound(area.height * topShare)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }

    /// Which of the displays (their frames) is nearest the point: the one it
    /// is on, else the closest, as Electron's `getDisplayNearestPoint`.
    public static func display(nearest point: CGPoint, among displays: [CGRect]) -> Int? {
        if let inside = displays.firstIndex(where: { contains($0, point) }) { return inside }
        func distance(_ r: CGRect) -> Double {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX)
            let dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return (dx * dx + dy * dy).squareRoot()
        }
        return displays.indices.min { distance(displays[$0]) < distance(displays[$1]) }
    }

    /// Rounds as JavaScript's `Math.round`: halves go up, negative ones too.
    static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    /// Half-open on the far edges, so a point on a shared edge is on one
    /// display only.
    static func contains(_ r: CGRect, _ p: CGPoint) -> Bool {
        p.x >= r.minX && p.x < r.maxX && p.y >= r.minY && p.y < r.maxY
    }
}

/// When the panel shows, stays and hides (the reference's `window.ts`).
/// The panel controller asks; these decide.
public enum PanelRules {
    /// A hotkey press this soon after the panel hid on losing the keys is
    /// ignored: pressing the hotkey to close the panel can take the keys
    /// from it first, hiding it, and the press would show it again at once.
    public static let toggleAfterBlurMs = 150.0
    /// How long after the panel loses the keys it is seen which window has
    /// them: the panel's, one of its companions' (a menu, Quick Look), or
    /// another app's.
    public static let focusSettleMs = 40.0

    public enum Toggle: Sendable, Equatable {
        /// Just hidden by losing the keys to this press.
        case ignore
        /// Kept open behind what is being worked in: back to it, not away.
        case focus
        case hide
        case show
    }

    /// What the hotkey does now. `msSinceBlurHide` is the time since the
    /// panel last hid on losing the keys, nil if it never has.
    public static func toggle(
        visible: Bool, keptOpen: Bool, isKey: Bool, msSinceBlurHide: Double?
    ) -> Toggle {
        if let since = msSinceBlurHide, since < toggleAfterBlurMs { return .ignore }
        guard visible else { return .show }
        return keptOpen && !isKey ? .focus : .hide
    }

    /// What keeps the panel up when it loses the keys.
    public struct Holds: Sendable, Equatable {
        /// Kept open (⌘⇧L, or the pin).
        public var keptOpen = false
        /// A file or folder is being chosen in a window of its own.
        public var held = false
        /// A window of the panel's own (a menu, Quick Look) is up and may
        /// have the keys.
        public var companion = false
        /// Files are being dragged out of it: that drag's own watch decides.
        public var draggingOut = false

        public init(keptOpen: Bool = false, held: Bool = false, companion: Bool = false, draggingOut: Bool = false) {
            self.keptOpen = keptOpen
            self.held = held
            self.companion = companion
            self.draggingOut = draggingOut
        }
    }

    public enum ResignKey: Sendable, Equatable {
        /// It stays.
        case stay
        /// Look again in `focusSettleMs` at who has the keys.
        case settle
        /// Stay while a drag from another app may be on its way here, else
        /// hide.
        case watchDrag
    }

    /// The panel has lost the keys.
    public static func resignKey(visible: Bool, holds: Holds) -> ResignKey {
        guard visible else { return .stay }
        if holds.held || holds.keptOpen || holds.draggingOut { return .stay }
        if holds.companion { return .settle }
        return .watchDrag
    }

    /// Who has the keys once things have settled.
    public enum KeyHolder: Sendable, Equatable {
        case panel, companion, elsewhere
    }

    /// Whether the panel hides, once it is seen who has the keys.
    public static func settled(_ holder: KeyHolder, keptOpen: Bool) -> Bool {
        holder == .elsewhere && !keptOpen
    }
}
