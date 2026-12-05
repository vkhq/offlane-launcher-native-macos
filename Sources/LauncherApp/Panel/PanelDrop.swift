#if canImport(AppKit)
import AppKit
import LauncherKit

/// Files, a link or text dragged onto the panel from another app, as the
/// Electron launcher's `useDrop` takes them: anywhere on the panel, the
/// search field too; not a drag that began in the panel itself, and nothing
/// while a form is open (its fields take text as ever). What it is
/// (`Dropped`) goes to `onDrop`, with the files' paths and whether ⌥ adds
/// them to what is held.
@MainActor
final class PanelDrop {
    /// The types the panel is a destination for.
    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .string] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    /// A form is open: nothing is taken.
    var refuses: () -> Bool = { false }
    var onDrop: (_ dropped: Dropped, _ paths: [String], _ add: Bool) -> Void = { _, _, _ in }

    /// What a drag over the panel would do: a copy, or nothing.
    func operation(_ info: NSDraggingInfo) -> NSDragOperation {
        // One of the panel's own: its text, or its files dragged out.
        if info.draggingSource != nil || refuses() { return [] }
        return .copy
    }

    /// The drag was let go of on the panel: whether it was taken.
    func perform(_ info: NSDraggingInfo) -> Bool {
        guard operation(info) == .copy else { return false }
        let (dropped, paths) = Self.read(info.draggingPasteboard)
        guard dropped != .nothing else { return false }
        onDrop(dropped, paths, NSEvent.modifierFlags.contains(.option))
        return true
    }

    /// What a drag's pasteboard holds, as a drop is told (`classifyDrop`):
    /// its files and those of them on this Mac, a file still to be written
    /// counting as one with none found; its addresses; its text.
    static func read(_ board: NSPasteboard) -> (Dropped, [String]) {
        let urls = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        let files = urls.filter(\.isFileURL)
        let found = files.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)?.count ?? 0
        let links = urls.filter { !$0.isFileURL }.map(\.absoluteString).joined(separator: "\n")
        let text = board.string(forType: .string) ?? ""
        let dropped = Dropped.classify(files: files.count + promises, found: found.count, uriList: links, text: text)
        return (dropped, found)
    }
}

/// The panel's root view: what the panel shows, and where drags from other
/// apps land.
final class PanelRootView: NSView {
    @MainActor var drop: PanelDrop? {
        didSet { if drop != nil { registerForDraggedTypes(PanelDrop.types) } else { unregisterDraggedTypes() } }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        drop?.operation(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        drop?.operation(sender) ?? []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drop?.operation(sender) == .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drop?.perform(sender) ?? false
    }
}
#endif
