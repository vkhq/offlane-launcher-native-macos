#if canImport(AppKit)
import AppKit
import Carbon
import LauncherKit
import Quartz
import XCTest

@testable import LauncherApp

/// What the effects asked of macOS, in order.
@MainActor
final class Asked<T> {
    var items: [T] = []
}

/// Each effect against temporary files, a clipboard of the test's own and a
/// fake app: what it hands macOS, and what it refuses.
@MainActor
final class AppEffectsTests: XCTestCase {
    var controller: PanelController!
    var effects: AppEffects!
    var board: NSPasteboard!
    var folder: URL!
    var sessions: [CoreSession] = []

    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        controller = PanelController()
        controller.dragLook = { DragLook(buttons: 0, dragCount: 1) }
        board = NSPasteboard(name: NSPasteboard.Name("app.offlane.launcher.test-\(UUID().uuidString)"))
        effects = AppEffects(panel: controller, pasteboard: board)
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("effects-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        effects?.previews.close()
        controller?.hide()
        board?.releaseGlobally()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    func eventually(_ what: String, seconds: Double = 10, _ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }

    func file(_ name: String, _ text: String = "hello") throws -> String {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url.path
    }

    static let textEdit = "/System/Applications/TextEdit.app"

    // MARK: open

    func testOpenIsResolvedAsGiven() throws {
        let path = try file("a b.txt")
        XCTAssertEqual(try AppEffects.opening(Contract.EffectOpen(path: path)), .urls([URL(fileURLWithPath: path)], with: nil))
        let address = "https://example.com/?q=fish%20%26%20chips"
        XCTAssertEqual(try AppEffects.opening(Contract.EffectOpen(url: address)), .urls([URL(string: address)!], with: nil))
        XCTAssertEqual(
            try AppEffects.opening(Contract.EffectOpen(app: Self.textEdit, path: path)),
            .urls([URL(fileURLWithPath: path)], with: URL(fileURLWithPath: Self.textEdit)))
        // With an app by its bundle id.
        guard case .urls(_, let finder?) = try AppEffects.opening(Contract.EffectOpen(app: "com.apple.finder", path: path))
        else { return XCTFail("Finder wasn't found by its bundle id") }
        XCTAssertEqual(finder.lastPathComponent, "Finder.app")
        // An app's own bundle is the app opened.
        XCTAssertEqual(try AppEffects.opening(Contract.EffectOpen(path: Self.textEdit)), .app(URL(fileURLWithPath: Self.textEdit)))
    }

    func testOpenRefusesWhatIsntThere() throws {
        func why(_ open: Contract.EffectOpen) -> String {
            do {
                _ = try AppEffects.opening(open)
                return "opened"
            } catch {
                return "\(error)"
            }
        }
        let path = try file("there.txt")
        XCTAssertEqual(why(Contract.EffectOpen(path: folder.appendingPathComponent("gone.txt").path)), "Couldn’t find gone.txt")
        XCTAssertEqual(why(Contract.EffectOpen(path: "relative/a.txt")), "Couldn’t find a.txt")
        XCTAssertEqual(why(Contract.EffectOpen(url: "not an address")), "That isn’t an address")
        XCTAssertEqual(why(Contract.EffectOpen(app: "app.offlane.nothing-here", path: path)), "Couldn’t find app.offlane.nothing-here")
        XCTAssertEqual(why(Contract.EffectOpen(app: "/Applications/Nothing Here.app", path: path)), "Couldn’t find Nothing Here")
        XCTAssertEqual(why(Contract.EffectOpen()), "There’s nothing to open")
    }

    func testOpenGoesToMacOSAsResolved() async throws {
        let asked = Asked<AppEffects.Opening>()
        effects.opener = { asked.items.append($0) }
        let path = try file("note.txt")
        try await effects.open(Contract.EffectOpen(path: path))
        try await effects.open(Contract.EffectOpen(path: Self.textEdit))
        XCTAssertEqual(asked.items, [.urls([URL(fileURLWithPath: path)], with: nil), .app(URL(fileURLWithPath: Self.textEdit))])
    }

    /// A fake app (in the background, so it takes nothing from the tests)
    /// that notes each time it starts: opened by itself, then with a file.
    func testOpenStartsAFakeApp() async throws {
        let marker = folder.appendingPathComponent("started.txt")
        let app = folder.appendingPathComponent("Fake.app", isDirectory: true)
        let macOS = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "app.offlane.launcher.test.fake-\(UUID().uuidString.prefix(8))",
            "CFBundleExecutable": "fake", "CFBundlePackageType": "APPL", "CFBundleName": "Fake",
            "LSBackgroundOnly": true,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let script = macOS.appendingPathComponent("fake")
        try Data("#!/bin/sh\necho started >> '\(marker.path)'\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        // It ends at once, which Launch Services may call a failure: what
        // counts is that it started.
        try? await AppEffects.workspaceOpen(.app(app))
        try await eventually("the fake app started") { (try? String(contentsOf: marker, encoding: .utf8)) == "started\n" }
        let note = try file("for the fake.txt")
        try? await AppEffects.workspaceOpen(.urls([URL(fileURLWithPath: note)], with: app))
        try await eventually("the fake app started with a file") {
            (try? String(contentsOf: marker, encoding: .utf8)) == "started\nstarted\n"
        }
    }

    // MARK: reveal

    func testRevealShowsWhatIsThere() async throws {
        let asked = Asked<[URL]>()
        effects.revealer = { asked.items.append($0) }
        let a = try file("a.txt")
        let b = try file("b.txt")
        try await effects.reveal([a, b])
        XCTAssertEqual(asked.items, [[URL(fileURLWithPath: a), URL(fileURLWithPath: b)]])
        do {
            try await effects.reveal([a, folder.appendingPathComponent("gone.txt").path])
            XCTFail("revealed what isn't there")
        } catch {
            XCTAssertEqual("\(error)", "Couldn’t find gone.txt")
        }
        XCTAssertEqual(asked.items.count, 1)
    }

    // MARK: copy

    func testCopyTextAndFiles() throws {
        try effects.copy(Contract.EffectCopy(text: "hello there"))
        XCTAssertEqual(board.string(forType: .string), "hello there")

        let a = try file("a.txt")
        let b = try file("b c.txt")
        try effects.copy(Contract.EffectCopy(files: [a, b]))
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(urls?.map(\.path), [a, b])
    }

    func testCopyRefusesAndLeavesTheClipboard() throws {
        try effects.copy(Contract.EffectCopy(text: "mine"))
        let count = board.changeCount
        XCTAssertThrowsError(try effects.copy(Contract.EffectCopy(files: [folder.appendingPathComponent("gone.txt").path])))
        XCTAssertThrowsError(try effects.copy(Contract.EffectCopy()))
        XCTAssertEqual(board.changeCount, count)
        XCTAssertEqual(board.string(forType: .string), "mine")
    }

    // MARK: paste

    /// Offlane's core holds Accessibility: with no core, or one that says
    /// Offlane isn't allowed, nothing is posted, the panel stays and the
    /// clipboard is as it was: the launcher then says it couldn't paste.
    func testPasteWithoutAccessibilityLeavesTheClipboard() async throws {
        let cores: [(fake: FakeCore, session: CoreSession)?] = [
            nil, try await fakeCore(FakeScenario.Access(trusted: false, selected: "a word")),
        ]
        for core in cores {
            effects.access = core.map { CoreAccess($0.session) } ?? CoreAccess(core: { nil })
            try effects.copy(Contract.EffectCopy(text: "mine"))
            let count = board.changeCount
            controller.show()
            let pasted = await effects.paste(Contract.EffectPaste(content: Contract.PasteContent(text: "x")))
            XCTAssertFalse(pasted)
            XCTAssertEqual(board.changeCount, count)
            XCTAssertEqual(board.string(forType: .string), "mine")
            XCTAssertTrue(controller.isShown)
            let selected = await effects.selectedText()
            XCTAssertNil(selected)
            let nothing = await effects.paste(Contract.EffectPaste(content: Contract.PasteContent()))
            XCTAssertFalse(nothing)
            if let core {
                let posted = await core.fake.posted
                XCTAssertEqual(posted, [])
            }
        }
    }

    /// A fake core over a session, greeted, with what it finds of
    /// Accessibility.
    func fakeCore(_ access: FakeScenario.Access) async throws -> (fake: FakeCore, session: CoreSession) {
        let fake = FakeCore(scenario: FakeScenario(name: "access", access: access))
        let session = CoreSession(channel: await fake.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "effects").params)
        sessions.append(session)
        return (fake, session)
    }

    /// With Offlane allowed, the keys of a paste, of a typed expansion and of
    /// reading the selection are posted by the core, and what is selected is
    /// read by it: the launcher posts nothing itself.
    func testPasteExpandAndTheSelectionGoThroughTheCore() async throws {
        try XCTSkipIf(NSWorkspace.shared.frontmostApplication == nil, "no app in front to paste into")
        try XCTSkipIf(IsSecureEventInputEnabled(), "a password field has the keys")
        let core = try await fakeCore(FakeScenario.Access(trusted: true, selected: "a word"))
        effects.access = CoreAccess(core.session)
        try effects.copy(Contract.EffectCopy(text: "mine"))
        controller.show()
        let pasted = await effects.paste(Contract.EffectPaste(content: Contract.PasteContent(text: "x")))
        XCTAssertTrue(pasted)
        XCTAssertFalse(controller.isShown)
        var posted = await core.fake.posted
        XCTAssertEqual(posted, [.commandV])
        // Nothing took the paste: the clipboard is put back.
        XCTAssertEqual(board.string(forType: .string), "mine")

        let expanded = await effects.expand(Contract.EffectExpand(
            erase: 2, content: Contract.ExpansionContent(text: "Hello"), retype: .space, cursorBack: 1))
        XCTAssertTrue(expanded)
        posted = await core.fake.posted
        XCTAssertEqual(posted, [.commandV, .delete, .delete, .commandV, .space, .left])
        XCTAssertEqual(board.string(forType: .string), "mine")

        let selected = await effects.selectedText()
        XCTAssertEqual(selected, "a word")
        let asked = await core.fake.selectionAsked
        XCTAssertEqual(asked.count, 1)
        let problems = await core.fake.problems
        XCTAssertEqual(problems, [])
    }

    func testTheClipboardIsReadAndPutBackAsItWas() throws {
        let system = MacPasteSystem(pasteboard: board, access: CoreAccess(core: { nil }))
        try effects.copy(Contract.EffectCopy(text: "mine"))
        let saved = try XCTUnwrap(system.readItems(maxBytes: Paster.maxSaved))
        XCTAssertNil(system.readItems(maxBytes: 2))
        let count = system.writeItems([[PasteboardEntry(Paster.textType, Data("passing".utf8))] + Paster.passing])
        XCTAssertEqual(count, board.changeCount)
        XCTAssertEqual(system.readText(), "passing")
        _ = system.writeItems(saved)
        XCTAssertEqual(system.readText(), "mine")
    }

    // MARK: choosing

    /// The core asks for an app: the panel is held while the dialog is up,
    /// and the app's path is the answer.
    func testChooseAppHoldsThePanelAndNamesTheApp() async throws {
        controller.show()
        effects.chooser = { [unowned self] dialog in
            XCTAssertTrue(self.controller.held)
            XCTAssertEqual(dialog.directoryURL?.path, "/Applications")
            XCTAssertTrue(dialog.canChooseFiles)
            XCTAssertFalse(dialog.allowsMultipleSelection)
            return [URL(fileURLWithPath: Self.textEdit)]
        }
        let chosen = await effects.choose(.app)
        XCTAssertEqual(chosen, .app(Self.textEdit))
        XCTAssertFalse(controller.held)
        XCTAssertTrue(controller.isShown)

        effects.chooser = { _ in [] }
        let none = await effects.choose(.app)
        XCTAssertEqual(none, .cancelled)
    }

    func testChooseFilesAndFolders() async throws {
        controller.show()
        effects.chooser = { [unowned self] dialog in
            XCTAssertTrue(dialog.canChooseDirectories)
            XCTAssertFalse(dialog.canChooseFiles)
            XCTAssertTrue(dialog.canCreateDirectories)
            return [self.folder]
        }
        let folder = await effects.choose(.scriptsFolder)
        XCTAssertEqual(folder, .paths([self.folder.path]))
        let a = try file("a.txt")
        let b = try file("b.txt")
        effects.chooser = { dialog in
            XCTAssertTrue(dialog.allowsMultipleSelection)
            XCTAssertFalse(dialog.canChooseDirectories)
            return [URL(fileURLWithPath: a), URL(fileURLWithPath: b)]
        }
        let files = await effects.choose(.files)
        XCTAssertEqual(files, .paths([a, b]))
    }

    // MARK: the rest

    func testOpenPageBringsOfflaneAndMenuBarNotesAreSaid() async throws {
        var opened = 0
        effects.openOfflane = {
            opened += 1
            return true
        }
        try await effects.openPage(Contract.OpenRequest(path: "/settings"))
        XCTAssertEqual(opened, 1)
        effects.openOfflane = { false }
        do {
            try await effects.openPage(Contract.OpenRequest(path: "/settings"))
            XCTFail("opened without Offlane")
        } catch {
            XCTAssertEqual("\(error)", "Couldn’t find Offlane")
        }
        var notes: [String] = []
        effects.onMenuBarNote = { notes.append($0) }
        effects.menuBarNote("Tea is ready")
        XCTAssertEqual(notes, ["Tea is ready"])
    }

    // MARK: Quick Look

    func testQuickLookOverThePanelAndAgainClosesIt() async throws {
        let path = try file("preview.txt", "Previewed over the launcher")
        controller.show()
        try effects.quickLook(path)
        XCTAssertEqual(effects.previews.url?.path, path)
        try await eventually("the preview is up") { QLPreviewPanel.shared().isVisible }
        XCTAssertTrue(effects.previews.isOpen)
        XCTAssertTrue(controller.isShown)
        XCTAssertGreaterThan(QLPreviewPanel.shared().level.rawValue, controller.panel.level.rawValue)
        XCTAssertTrue(controller.companions.contains { $0 === QLPreviewPanel.shared() })

        try effects.quickLook(path)
        XCTAssertFalse(effects.previews.isOpen)
        // Quick Look animates itself away.
        try await eventually("the preview closed") { !QLPreviewPanel.shared().isVisible }
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.companions.isEmpty)

        // Hiding the panel takes it away too, however soon after it came
        // up, and closing it again meanwhile changes nothing: Quick Look
        // keeps the file until its animation is over.
        controller.show()
        try effects.quickLook(path)
        try await eventually("the preview is up again") { QLPreviewPanel.shared().isVisible }
        controller.hide()
        XCTAssertFalse(effects.previews.isOpen)
        XCTAssertTrue(controller.companions.isEmpty)
        effects.previews.close()
        try await eventually("the preview closed again") { !QLPreviewPanel.shared().isVisible }
        try await eventually("the file let go") { self.effects.previews.url == nil }

        XCTAssertThrowsError(try effects.quickLook(folder.appendingPathComponent("gone.txt").path))
    }

    // MARK: dragging out

    func testDragOutNeedsTheButtonStillDown() throws {
        let path = try file("drag.txt")
        controller.show()
        XCTAssertFalse(effects.dragOut([path]))
        XCTAssertFalse(controller.draggingOut)
    }

    /// Where the drag ended decides: back on the panel it stays; elsewhere
    /// it hides once the drop has had time to land, unless kept open.
    func testWhereADragOutEnds() async throws {
        controller.show()
        let frame = controller.panel.frame
        controller.beginDragOut()
        XCTAssertTrue(controller.draggingOut)
        controller.dragOutEnded(at: CGPoint(x: frame.midX, y: frame.midY))
        XCTAssertFalse(controller.draggingOut)
        try await Task.sleep(for: .milliseconds(Int(DragWatch.dropGraceMs) + 200))
        XCTAssertTrue(controller.isShown)

        controller.beginDragOut()
        controller.dragOutEnded(at: CGPoint(x: frame.minX - 40, y: frame.midY))
        XCTAssertTrue(controller.isShown, "the drop is given time to land")
        try await eventually("hidden after the drop", seconds: 3) { !self.controller.isShown }

        controller.show()
        controller.keepOpen(true)
        controller.beginDragOut()
        controller.dragOutEnded(at: CGPoint(x: frame.minX - 40, y: frame.midY))
        try await Task.sleep(for: .milliseconds(Int(DragWatch.dropGraceMs) + 200))
        XCTAssertTrue(controller.isShown)
    }

    /// The row under the pointer, as the list is laid out and scrolled.
    func testTheRowUnderThePointer() {
        let rows = (0..<3).map { Item(id: "app:\($0)", source: "app", title: "\($0)", actions: ["open"]) }
        controller.results.show(ResultsShown(sections: [ResultSection(heading: "Applications", items: rows)]))
        // 4 pt over the 33 pt header, then 38 pt rows.
        let heading = CGFloat(PanelLayout.listTop + PanelLayout.heading)
        let row = CGFloat(PanelLayout.row)
        XCTAssertNil(controller.results.row(atListY: heading / 2))
        XCTAssertEqual(controller.results.row(atListY: heading + 1)?.id, "app:0")
        XCTAssertEqual(controller.results.row(atListY: heading + row + 1)?.id, "app:1")
        XCTAssertEqual(controller.results.row(atListY: heading + 2 * row + 1)?.id, "app:2")
        XCTAssertNil(controller.results.row(atListY: heading + 3 * row + 1))
        XCTAssertNil(controller.results.row(atListY: -1))
    }
}
#endif
