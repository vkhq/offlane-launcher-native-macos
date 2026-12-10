#if canImport(AppKit)
import AppKit
import LauncherKit

/// Where the pointer last was, for the panel's lists (the results, a grid's
/// cells, the menu beside ⌘K): a row is selected by the pointer only when
/// the pointer really moved onto it, as the Electron launcher's
/// `onMouseMove` compares the place with the last. Whenever what is under
/// the pointer changes without it moving (rows arrive, the list scrolls, a
/// key moves the selection, the panel shows) the place is noted as still,
/// so a hover that change brings isn't a move.
///
/// The place is the pointer's on screen: the panel grows and shrinks from
/// its top as rows come, which moves a point in its window's coordinates
/// (whose origin is at the bottom) though the pointer stays put.
@MainActor
enum PanelPointer {
    /// Where the pointer is now (tests put their own).
    static var location: @MainActor () -> CGPoint = { NSEvent.mouseLocation }
    private static var watch = PointerWatch()

    /// The pointer is over a row now: true if it moved there.
    static func moved() -> Bool {
        let at = location()
        return watch.moved(x: Double(at.x), y: Double(at.y))
    }

    /// What is under the pointer changes, the pointer staying where it is.
    static func still() {
        let at = location()
        watch.still(x: Double(at.x), y: Double(at.y))
    }
}
#endif
