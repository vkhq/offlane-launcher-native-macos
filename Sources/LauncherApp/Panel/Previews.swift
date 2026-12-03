#if canImport(AppKit)
import AppKit
import Quartz

/// Quick Look over the panel: macOS's own preview window, above the panel,
/// with the panel keeping the keys. Esc, space and ⌘Y close it, as they
/// close a preview anywhere else (the panel's keys, `PanelCore`); clicked,
/// it may take the keys without the panel hiding (a companion), and the
/// panel takes them back once it closes. The panel is its controller
/// (`LauncherPanel`'s preview panel control), while it has a file to show.
@MainActor
final class Previews: NSObject {
    /// What is previewed, while a preview is up.
    private(set) var url: URL?
    /// It came up, or went: for the panel to keep it as a companion.
    var onOpen: (NSWindow) -> Void = { _ in }
    var onClose: (NSWindow) -> Void = { _ in }
    private var closing: NSObjectProtocol?

    /// Above the panel, which is at the pop-up menu level.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)

    var isOpen: Bool {
        url != nil && QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    /// Previews the file, or closes the preview that is up.
    func toggle(_ file: URL) {
        if isOpen { return close() }
        url = file
        guard let preview = QLPreviewPanel.shared() else { return }
        preview.level = Self.level
        preview.updateController()
        preview.dataSource = self
        preview.delegate = self
        preview.reloadData()
        onOpen(preview)
        if closing == nil {
            closing = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: preview, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.closed() }
            }
        }
        // Up without the keys: they stay in the panel's field.
        preview.orderFront(nil)
    }

    /// Closes the preview, if one is up.
    func close() {
        guard url != nil else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), let preview = QLPreviewPanel.shared(), preview.isVisible {
            preview.orderOut(nil)
        }
        closed()
    }

    /// It went, by its own close button or ours.
    private func closed() {
        guard url != nil else { return }
        url = nil
        if QLPreviewPanel.sharedPreviewPanelExists(), let preview = QLPreviewPanel.shared() {
            onClose(preview)
        }
    }

    /// The panel's part as its controller.
    var accepts: Bool { url != nil }

    func begin(_ preview: QLPreviewPanel) {
        preview.dataSource = self
        preview.delegate = self
    }

    func end(_ preview: QLPreviewPanel) {
        if preview.dataSource === self { preview.dataSource = nil }
        if preview.delegate === self { preview.delegate = nil }
    }
}

extension Previews: @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        url == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        url as NSURL?
    }
}
#endif
