#if canImport(AppKit)
import AppKit
import LauncherKit
import UniformTypeIdentifiers

/// Carries out the core's effects on this Mac: opening with the app coming
/// forward, Finder showing files, the clipboard, pasting into the app that
/// was in front (its keys posted by Offlane's core, which holds
/// Accessibility), Quick Look over the panel, dragging files
/// out; and the dialogs and the selection the core asks of the screen, the
/// dialogs as sheets on the panel (which stays while they are up). It does
/// what it is given and decides nothing of what an action does.
@MainActor
final class AppEffects: EffectHost {
    /// What `open` comes to: files or addresses (with an app other than
    /// their own), or an app by itself.
    enum Opening: Equatable {
        case urls([URL], with: URL?)
        case app(URL)
    }

    private unowned let panel: PanelController
    let previews = Previews()
    let dragSource = DragOutSource()
    var pasteboard: NSPasteboard
    /// What needs Accessibility, asked of Offlane's core: the panel's link
    /// to it, set by `PanelCore`; with none, nothing is posted or read.
    var access = CoreAccess(core: { nil })
    private(set) lazy var paster = Paster(
        system: { [unowned self] in MacPasteSystem(pasteboard: self.pasteboard, access: self.access) },
        hidePanel: { [unowned self] in self.panel.hide() },
        holdHistory: { [unowned self] on in self.onClipboardHold(on) })

    /// Opening, by macOS (tests give their own).
    var opener: @MainActor (Opening) async throws -> Void = { try await AppEffects.workspaceOpen($0) }
    /// Showing in Finder, with Finder in front.
    var revealer: @MainActor ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    /// The person's choice in an open dialog; none if they made none.
    var chooser: (@MainActor (NSOpenPanel) async -> [URL])?
    /// The clipboard is about to change for reading what is selected, and
    /// back: told to the core, whose clipboard history leaves it alone.
    var onClipboardHold: @MainActor (Bool) -> Void = { _ in }
    /// A short note by the menu bar icon.
    var onMenuBarNote: @MainActor (String) -> Void = { NSLog("Offlane Launcher: \($0)") }
    /// Opens Offlane; false if it isn't found (tests give their own).
    var openOfflane: @MainActor () -> Bool = { OfflaneApp.open() }
    /// The mouse event that last moved the pointer with the button down in
    /// the panel, for a drag out to begin with.
    var dragEvent: @MainActor () -> NSEvent? = { nil }
    /// Where a drag out of the Top-Edge Tray began, while its button is
    /// down: the core's drag-out starts from there rather than the panel.
    var trayDrag: @MainActor () -> (view: NSView, event: NSEvent)? = { nil }
    /// A drag out of the tray ended.
    var trayDragEnded: @MainActor () -> Void = {}
    let trayDragSource = DragOutSource()

    init(panel: PanelController, pasteboard: NSPasteboard = .general) {
        self.panel = panel
        self.pasteboard = pasteboard
        previews.onOpen = { [weak panel, weak previews] window in
            panel?.addCompanion(window, close: { previews?.close() })
        }
        previews.onClose = { [weak panel] window in panel?.removeCompanion(window) }
        panel.panel.previews = previews
        dragSource.onEnded = { [weak panel] point in panel?.dragOutEnded(at: point) }
        trayDragSource.onEnded = { [weak self] _ in self?.trayDragEnded() }
    }

    // MARK: EffectHost

    func hidePanel() { panel.hide() }

    func showPanel() { panel.show() }

    /// The panel stays up though it loses the keys, until it next hides.
    func keepOpen() { panel.hold(true) }

    func open(_ open: Contract.EffectOpen) async throws {
        try await opener(try Self.opening(open))
    }

    func reveal(_ paths: [String]) async throws {
        revealer(try paths.map(Self.existing))
    }

    func copy(_ copy: Contract.EffectCopy) throws {
        var objects: [any NSPasteboardWriting] = []
        for path in copy.files ?? [] { objects.append(try Self.existing(path) as NSURL) }
        if let text = copy.text {
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            objects.append(item)
        }
        guard !objects.isEmpty else { throw EffectError("There’s nothing to copy") }
        pasteboard.clearContents()
        guard pasteboard.writeObjects(objects) else { throw EffectError("Couldn’t copy that") }
    }

    /// Text only: a picture to paste comes in a binary frame, which no
    /// answer carries yet.
    func paste(_ paste: Contract.EffectPaste) async -> Bool {
        guard let text = paste.content.text else { return false }
        return await paster.paste(.text(text), cursorBack: paste.cursorBack ?? 0)
    }

    func quickLook(_ path: String) throws {
        let url = try Self.existing(path)
        if previews.isOpen { return previews.close() }
        // Unwatched, it could stand over nothing.
        guard panel.isShown else { return }
        previews.toggle(url)
    }

    /// A page of Offlane's own window: Offlane comes to the front (which
    /// page is Offlane's to show; the launcher can't name it yet).
    func openPage(_ request: Contract.OpenRequest) async throws {
        guard openOfflane() else { throw EffectError("Couldn’t find Offlane") }
    }

    func expand(_ expand: Contract.EffectExpand) async -> Bool {
        await paster.expand(expand)
    }

    /// The system's AirDrop sheet for the files, which must be there.
    func airDrop(_ paths: [String]) async throws {
        let urls = try paths.map(Self.existing)
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            throw EffectError("AirDrop isn’t available")
        }
        service.perform(withItems: urls)
    }

    func beep() { NSSound.beep() }

    /// The system's own sound for each of the screen's, as the Electron
    /// app plays: soft, short and the same on every Mac.
    func sound(_ sound: Contract.LauncherSound) {
        let name: NSSound.Name
        switch sound {
        case .listenStart: name = "Tink"
        case .listenStop: name = "Pop"
        default: return
        }
        NSSound(named: name)?.play()
    }

    func menuBarNote(_ text: String) { onMenuBarNote(text) }

    // MARK: The screen's dialogs

    /// Has the person choose, as the core asks: an app, files, a file or a
    /// folder, the snippets file or the scripts folder.
    func choose(_ choice: Contract.LauncherChoice) async -> ScreenDriver.Choice {
        let dialog = NSOpenPanel()
        dialog.prompt = "Choose"
        dialog.allowsMultipleSelection = false
        dialog.canCreateDirectories = false
        switch choice {
        case .app:
            dialog.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            dialog.allowedContentTypes = [.application]
            dialog.canChooseFiles = true
            dialog.canChooseDirectories = false
            dialog.treatsFilePackagesAsDirectories = false
            guard let url = await ask(dialog).first else { return .cancelled }
            return .app(url.path)
        case .files:
            dialog.canChooseFiles = true
            dialog.canChooseDirectories = false
            dialog.allowsMultipleSelection = true
        case .scriptsFolder:
            dialog.canChooseFiles = false
            dialog.canChooseDirectories = true
            dialog.canCreateDirectories = true
        case .snippetsFile:
            dialog.canChooseFiles = true
            dialog.canChooseDirectories = false
        default:
            dialog.canChooseFiles = true
            dialog.canChooseDirectories = true
        }
        let urls = await ask(dialog)
        return urls.isEmpty ? .cancelled : .paths(urls.map(\.path))
    }

    func selectedText() async -> String? {
        await paster.selectedText()?.text
    }

    func dragOut(_ paths: [String]) -> Bool {
        if let origin = trayDrag() {
            guard !paths.isEmpty, NSEvent.pressedMouseButtons & 1 != 0,
                  paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }),
                  trayDragSource.begin(paths, with: origin.event, in: origin.view) != nil
            else {
                trayDragEnded()
                return false
            }
            return true
        }
        guard !paths.isEmpty, panel.isShown, NSEvent.pressedMouseButtons & 1 != 0,
              let event = dragEvent(), let view = panel.panel.contentView,
              // All or none: part of them dropped elsewhere would mislead.
              paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) })
        else { return false }
        panel.beginDragOut()
        guard dragSource.begin(paths, with: event, in: view) != nil else {
            panel.endDragOut()
            return false
        }
        return true
    }

    // MARK: Parts

    /// A dialog as a sheet on the panel, which stays while it is up; on its
    /// own, with this app in front, when the panel isn't up.
    private func ask(_ dialog: NSOpenPanel) async -> [URL] {
        if let chooser {
            panel.hold(true)
            defer { panel.hold(false) }
            return await chooser(dialog)
        }
        if panel.isShown {
            panel.hold(true)
            defer { panel.hold(false) }
            let answer = await dialog.beginSheetModal(for: panel.panel)
            return answer == .OK ? dialog.urls : []
        }
        NSApp.activate()
        let answer = await dialog.begin()
        return answer == .OK ? dialog.urls : []
    }

    /// A file or folder that is there; why not, said as the core's rows say
    /// it.
    static func existing(_ path: String) throws -> URL {
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
            throw EffectError("Couldn’t find \((path as NSString).lastPathComponent)")
        }
        return URL(fileURLWithPath: path)
    }

    /// An app by its path, else its bundle id.
    static func app(_ ref: String) throws -> URL {
        if ref.hasPrefix("/") {
            guard FileManager.default.fileExists(atPath: ref) else {
                throw EffectError("Couldn’t find \(((ref as NSString).lastPathComponent as NSString).deletingPathExtension)")
            }
            return URL(fileURLWithPath: ref)
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ref) else {
            throw EffectError("Couldn’t find \(ref)")
        }
        return url
    }

    /// What an `open` effect comes to: an address or a file, with `app` if
    /// given; an app's own bundle by itself is the app opened.
    static func opening(_ open: Contract.EffectOpen) throws -> Opening {
        let with = try open.app.map(app)
        if let address = open.url {
            guard let url = URL(string: address), url.scheme != nil else {
                throw EffectError("That isn’t an address")
            }
            return .urls([url], with: with)
        }
        if let path = open.path {
            let url = try existing(path)
            if with == nil, url.pathExtension == "app" { return .app(url) }
            return .urls([url], with: with)
        }
        if let with { return .app(with) }
        throw EffectError("There’s nothing to open")
    }

    /// Opens through Launch Services, what is opened coming to the front.
    static func workspaceOpen(_ opening: Opening) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let finished: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { _, error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
            switch opening {
            case .urls(let urls, let app?):
                NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration, completionHandler: finished)
            case .urls(let urls, nil):
                guard let url = urls.first, urls.count == 1 else {
                    return done.resume(throwing: EffectError("There’s nothing to open"))
                }
                NSWorkspace.shared.open(url, configuration: configuration, completionHandler: finished)
            case .app(let app):
                NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: finished)
            }
        }
    }
}
#endif
