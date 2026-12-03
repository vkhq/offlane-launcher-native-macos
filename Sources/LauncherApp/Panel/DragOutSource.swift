#if canImport(AppKit)
import AppKit
import LauncherKit

/// Files dragged out of the panel, as Finder drags them: copied where they
/// are dropped (the files stay where they are), never dropped back on the
/// launcher itself. When the drag ends, `onEnded` gets where, in screen
/// points.
@MainActor
final class DragOutSource: NSObject {
    var onEnded: (CGPoint) -> Void = { _ in }

    /// The side of the picture dragged under the pointer: a file's icon as
    /// Finder drags one.
    static let iconSide: CGFloat = 32

    /// Begins dragging the files from `view`, with the mouse event that
    /// moved the pointer last; nil if it couldn't.
    func begin(_ paths: [String], with event: NSEvent, in view: NSView) -> NSDraggingSession? {
        guard !paths.isEmpty else { return nil }
        let at = view.convert(event.locationInWindow, from: nil)
        let side = Self.iconSide
        let items = paths.enumerated().map { place, path in
            let item = NSDraggingItem(pasteboardWriter: URL(fileURLWithPath: path) as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: path)
            let offset = CGFloat(place) * side / 4
            item.setDraggingFrame(
                CGRect(x: at.x - side / 2 + offset, y: at.y - side / 2 - offset, width: side, height: side), contents: icon)
            return item
        }
        let session = view.beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        return session
    }
}

extension DragOutSource: @preconcurrency NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnded(screenPoint)
    }
}
#endif
