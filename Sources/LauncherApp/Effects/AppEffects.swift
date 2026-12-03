#if canImport(AppKit)
import AppKit
import LauncherKit
import UniformTypeIdentifiers

/// Carries out the core's effects on this Mac, as the Electron launcher's
/// main process does them: opening with the app coming forward, Finder
/// showing files, the clipboard, pasting into the app that was in front
/// (Accessibility), Quick Look over the panel, the choose dialogs as sheets
/// on the panel (which stays while they are up), dragging files out. It
/// does what it is given and decides nothing of what an action does.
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
    private(set) lazy var paster = Paster(
        system: { [unowned self] in MacPasteSystem(pasteboard: self.pasteboard) },
        hidePanel: { [unowned self] in self.panel.hide() },
        holdHistory: { [unowned self] on in self.onClipboardHold(on) })

    /// Opening, by macOS (tests give their own).
    var opener: @MainActor (Opening) async throws -> Void = { try await AppEffects.workspaceOpen($0) }
    /// Showing in Finder, with Finder in front.
    var revealer: @MainActor ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    /// The person's choice in an open dialog; nil if they made none.
    var chooser: (@MainActor (NSOpenPanel) async -> URL?)?
    /// The clipboard is about to change for reading what is selected, and
    /// back: told to the core, whose clipboard history leaves it alone.
    var onClipboardHold: @MainActor (Bool) -> Void = { _ in }
    /// The mouse event that last moved the pointer with the button down in
    /// the panel, for a drag out to begin with.
    var dragEvent: @MainActor () -> NSEvent? = { nil }

    init(panel: PanelController, pasteboard: NSPasteboard = .general) {
        self.panel = panel
        self.pasteboard = pasteboard
        previews.onOpen = { [weak panel, weak previews] window in
            panel?.addCompanion(window, close: { previews?.close() })
        }
        previews.onClose = { [weak panel] window in panel?.removeCompanion(window) }
        panel.panel.previews = previews
        dragSource.onEnded = { [weak panel] point in panel?.dragOutEnded(at: point) }
    }

    // MARK: EffectHost

    func hidePanel() { panel.hide() }

    func open(_ open: Effect.Open) async throws {
        try await opener(try Self.opening(open))
    }

    func reveal(_ paths: [String]) async throws {
        revealer(try paths.map(Self.existing))
    }

    func copy(_ copy: Effect.Copy) throws {
        var objects: [any NSPasteboardWriting] = []
        for path in copy.files ?? [] { objects.append(try Self.existing(path) as NSURL) }
        let item = NSPasteboardItem()
        if let text = copy.text { item.setString(text, forType: .string) }
        if let png = copy.png {
            guard let data = Data(base64Encoded: png) else { throw EffectError("That picture can’t be read") }
            item.setData(data, forType: .png)
        }
        if !item.types.isEmpty || objects.isEmpty {
            if copy.transient == true {
                for entry in Paster.passing { item.setData(entry.data, forType: NSPasteboard.PasteboardType(entry.type)) }
            }
            objects.append(item)
        }
        guard copy.text != nil || copy.png != nil || !(copy.files ?? []).isEmpty else {
            throw EffectError("There’s nothing to copy")
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects(objects) else { throw EffectError("Couldn’t copy that") }
    }

    func paste(_ paste: Effect.Paste) async -> Bool {
        let content: Paster.Content
        if let text = paste.text {
            content = .text(text)
        } else if let png = paste.png, let data = Data(base64Encoded: png) {
            content = .png(data)
        } else {
            return false
        }
        return await paster.paste(content, cursorBack: paste.cursorBack ?? 0)
    }

    func quickLook(_ path: String) throws {
        let url = try Self.existing(path)
        if previews.isOpen { return previews.close() }
        // Unwatched, it could stand over nothing.
        guard panel.isShown else { return }
        previews.toggle(url)
    }

    func chooseApp(_ choose: Effect.Choose) async -> LauncherAnswers.Chosen.App? {
        let dialog = NSOpenPanel()
        dialog.prompt = choose.prompt ?? "Choose"
        dialog.directoryURL = URL(fileURLWithPath: choose.from ?? "/Applications", isDirectory: true)
        dialog.allowedContentTypes = [.application]
        dialog.canChooseFiles = true
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.treatsFilePackagesAsDirectories = false
        guard let url = await ask(dialog) else { return nil }
        return Self.chosenApp(url)
    }

    func chooseFolder(_ choose: Effect.Choose) async -> String? {
        let dialog = NSOpenPanel()
        dialog.prompt = choose.prompt ?? "Choose"
        if let from = choose.from { dialog.directoryURL = URL(fileURLWithPath: from, isDirectory: true) }
        dialog.canChooseFiles = false
        dialog.canChooseDirectories = true
        dialog.canCreateDirectories = true
        dialog.allowsMultipleSelection = false
        return await ask(dialog)?.path
    }

    func selectedText() async -> String? {
        await paster.selectedText()?.text
    }

    func dragOut(_ paths: [String]) -> Bool {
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
    private func ask(_ dialog: NSOpenPanel) async -> URL? {
        if let chooser {
            panel.hold(true)
            defer { panel.hold(false) }
            return await chooser(dialog)
        }
        if panel.isShown {
            panel.hold(true)
            defer { panel.hold(false) }
            let answer = await dialog.beginSheetModal(for: panel.panel)
            return answer == .OK ? dialog.url : nil
        }
        NSApp.activate()
        let answer = await dialog.begin()
        return answer == .OK ? dialog.url : nil
    }

    /// The app at `url`, as the core is told of it.
    static func chosenApp(_ url: URL) -> LauncherAnswers.Chosen.App {
        LauncherAnswers.Chosen.App(
            path: url.path, bundleId: Bundle(url: url)?.bundleIdentifier,
            name: url.deletingPathExtension().lastPathComponent)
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
    static func app(_ ref: Effect.AppRef) throws -> URL {
        if let path = ref.path, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let id = ref.bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return url
        }
        let name = ref.path.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        throw EffectError("Couldn’t find \(name ?? ref.bundleId ?? "the app")")
    }

    /// What an `open` effect comes to.
    static func opening(_ open: Effect.Open) throws -> Opening {
        let with = try open.with.map(app)
        if let address = open.url {
            guard let url = URL(string: address), url.scheme != nil else {
                throw EffectError("That isn’t an address")
            }
            return .urls([url], with: with)
        }
        if let path = open.path { return .urls([try existing(path)], with: with) }
        if let ref = open.app { return .app(try app(ref)) }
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
