#if canImport(AppKit)
import AppKit
import Quartz

/// Quick Look over the panel: macOS's own preview window, above the panel,
/// with the panel keeping the keys. Esc, space and ⌘Y close it, as they
/// close a preview anywhere else (the panel's keys, `PanelCore`); clicked,
/// it may take the keys without the panel hiding (a companion), and the
/// panel takes them back once it closes. The panel is its controller
/// (`LauncherPanel`'s preview panel control), while it has a file to show.
///
/// Closing is Quick Look's own animation, and its data source must keep
/// the file until that ends: emptied midway, with the panel (its
/// controller) already hidden, Quick Look never finishes and stays on
/// screen. So the file is let go only once Quick Look ends the panel's
/// control (or the window closes, or it is seen gone), and it is ordered
/// out once.
@MainActor
final class Previews: NSObject {
    /// What is previewed, while a preview is up or going.
    private(set) var url: URL?
    /// It came up, or went: for the panel to keep it as a companion.
    var onOpen: (NSWindow) -> Void = { _ in }
    var onClose: (NSWindow) -> Void = { _ in }
    private var closing: NSObjectProtocol?
    /// Asked to close; Quick Look is taking itself away.
    private(set) var isClosing = false
    private var watch: Task<Void, Never>?

    /// Above the panel, which is at the pop-up menu level.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
    /// How long Quick Look may take to go before it is taken as gone.
    static let closeLimit: Duration = .seconds(3)

    private var preview: QLPreviewPanel? {
        QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
    }

    var isOpen: Bool {
        url != nil && !isClosing && preview?.isVisible == true
    }

    /// Previews the file, or closes the preview that is up.
    func toggle(_ file: URL) {
        if isOpen { return close() }
        watch?.cancel()
        isClosing = false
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

    /// Closes the preview, if one is up: Quick Look animates itself away,
    /// keeping the file until it has gone.
    func close() {
        guard url != nil, !isClosing else { return }
        isClosing = true
        guard let preview, preview.isVisible else { return closed() }
        preview.orderOut(nil)
        // Should Quick Look never say it is done, it is taken as gone once
        // it no longer shows.
        watch = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            let deadline = clock.now + Self.closeLimit
            while clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.isClosing else { return }
                if self.preview?.isVisible != true { return self.closed() }
            }
            self?.closed()
        }
    }

    /// It went, by its own close button or ours.
    private func closed() {
        watch?.cancel()
        watch = nil
        isClosing = false
        guard url != nil else { return }
        url = nil
        if let preview { onClose(preview) }
    }

    /// The panel's part as its controller.
    var accepts: Bool { url != nil }

    func begin(_ preview: QLPreviewPanel) {
        preview.dataSource = self
        preview.delegate = self
    }

    /// Quick Look let go of the panel: as it finishes closing, or when the
    /// keys move while it stays up (then the file stays too).
    func end(_ preview: QLPreviewPanel) {
        if preview.dataSource === self { preview.dataSource = nil }
        if preview.delegate === self { preview.delegate = nil }
        if isClosing || !preview.isVisible { closed() }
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
