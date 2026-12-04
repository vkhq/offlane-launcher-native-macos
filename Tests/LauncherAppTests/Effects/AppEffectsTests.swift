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
        XCTAssertEqual(try AppEffects.opening(Effect.Open(path: path)), .urls([URL(fileURLWithPath: path)], with: nil))
        let address = "https://example.com/?q=fish%20%26%20chips"
        XCTAssertEqual(try AppEffects.opening(Effect.Open(url: address)), .urls([URL(string: address)!], with: nil))
        XCTAssertEqual(
            try AppEffects.opening(Effect.Open(path: path, with: Effect.AppRef(path: Self.textEdit))),
            .urls([URL(fileURLWithPath: path)], with: URL(fileURLWithPath: Self.textEdit)))
        guard case .app(let finder) = try AppEffects.opening(Effect.Open(app: Effect.AppRef(bundleId: "com.apple.finder")))
        else { return XCTFail("Finder wasn't found by its bundle id") }
        XCTAssertEqual(finder.lastPathComponent, "Finder.app")
        // A path that is gone falls back to the bundle id.
        XCTAssertEqual(
            try AppEffects.opening(Effect.Open(app: Effect.AppRef(bundleId: "com.apple.TextEdit", path: "/Gone/TextEdit.app"))),
            .app(URL(fileURLWithPath: Self.textEdit)))
    }

    func testOpenRefusesWhatIsntThere() throws {
        func why(_ open: Effect.Open) -> String {
            do {
                _ = try AppEffects.opening(open)
                return "opened"
            } catch {
                return "\(error)"
            }
        }
        XCTAssertEqual(why(Effect.Open(path: folder.appendingPathComponent("gone.txt").path)), "Couldn’t find gone.txt")
        XCTAssertEqual(why(Effect.Open(path: "relative/a.txt")), "Couldn’t find a.txt")
        XCTAssertEqual(why(Effect.Open(url: "not an address")), "That isn’t an address")
        XCTAssertEqual(why(Effect.Open(app: Effect.AppRef(bundleId: "app.offlane.nothing-here"))), "Couldn’t find app.offlane.nothing-here")
        XCTAssertEqual(why(Effect.Open(app: Effect.AppRef(path: "/Applications/Nothing Here.app"))), "Couldn’t find Nothing Here")
        XCTAssertEqual(why(Effect.Open()), "There’s nothing to open")
    }

    func testOpenGoesToMacOSAsResolved() async throws {
        let asked = Asked<AppEffects.Opening>()
        effects.opener = { asked.items.append($0) }
        let path = try file("note.txt")
        try await effects.open(Effect.Open(path: path))
        try await effects.open(Effect.Open(app: Effect.AppRef(path: Self.textEdit)))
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

    func testCopyTextFilesAndPictures() throws {
        try effects.copy(Effect.Copy(text: "hello there"))
        XCTAssertEqual(board.string(forType: .string), "hello there")
        XCTAssertFalse(board.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) ?? true)

        try effects.copy(Effect.Copy(text: "passing", transient: true))
        XCTAssertEqual(board.string(forType: .string), "passing")
        XCTAssertTrue(board.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) ?? false)

        let a = try file("a.txt")
        let b = try file("b c.txt")
        try effects.copy(Effect.Copy(files: [a, b]))
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(urls?.map(\.path), [a, b])

        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try effects.copy(Effect.Copy(png: png.base64EncodedString()))
        XCTAssertEqual(board.data(forType: .png), png)
    }

    func testCopyRefusesAndLeavesTheClipboard() throws {
        try effects.copy(Effect.Copy(text: "mine"))
        let count = board.changeCount
        XCTAssertThrowsError(try effects.copy(Effect.Copy(files: [folder.appendingPathComponent("gone.txt").path])))
        XCTAssertThrowsError(try effects.copy(Effect.Copy(png: "not base64!")))
        XCTAssertThrowsError(try effects.copy(Effect.Copy()))
        XCTAssertEqual(board.changeCount, count)
        XCTAssertEqual(board.string(forType: .string), "mine")
    }

    // MARK: paste

    /// Without Accessibility (the CI Mac grants none), nothing is posted, the
    /// panel stays and the clipboard is as it was: the caller then does what
    /// the core said to do otherwise.
    func testPasteWithoutAccessibilityLeavesTheClipboard() async throws {
        try XCTSkipIf(MacPasteSystem.accessibility, "this Mac lets the tests post keys")
        try effects.copy(Effect.Copy(text: "mine"))
        let count = board.changeCount
        controller.show()
        let pasted = await effects.paste(Effect.Paste(text: "x"))
        XCTAssertFalse(pasted)
        XCTAssertEqual(board.changeCount, count)
        XCTAssertEqual(board.string(forType: .string), "mine")
        XCTAssertTrue(controller.isShown)
        let selected = await effects.selectedText()
        XCTAssertNil(selected)
        let nothing = await effects.paste(Effect.Paste())
        XCTAssertFalse(nothing)
    }

    /// ⌘V's key in the layout in use (the CI Mac's is ABC, where it is
    /// where the ANSI V is).
    func testTheLayoutsKeyForALetter() throws {
        let v = try XCTUnwrap(MacPasteSystem.key(for: "v"), "no layout that types letters")
        let c = try XCTUnwrap(MacPasteSystem.key(for: "c"))
        XCTAssertEqual(v, CGKeyCode(kVK_ANSI_V))
        XCTAssertEqual(c, CGKeyCode(kVK_ANSI_C))
    }

    func testTheClipboardIsReadAndPutBackAsItWas() throws {
        let system = MacPasteSystem(pasteboard: board)
        try effects.copy(Effect.Copy(text: "mine"))
        let saved = try XCTUnwrap(system.readItems(maxBytes: Paster.maxSaved))
        XCTAssertNil(system.readItems(maxBytes: 2))
        let count = system.writeItems([[PasteboardEntry(Paster.textType, Data("passing".utf8))] + Paster.passing])
        XCTAssertEqual(count, board.changeCount)
        XCTAssertEqual(system.readText(), "passing")
        _ = system.writeItems(saved)
        XCTAssertEqual(system.readText(), "mine")
    }

    // MARK: choosing

    func testChooseAppHoldsThePanelAndNamesTheApp() async throws {
        controller.show()
        effects.chooser = { [unowned self] dialog in
            XCTAssertTrue(self.controller.held)
            XCTAssertEqual(dialog.prompt, "Open")
            XCTAssertEqual(dialog.directoryURL?.path, "/Applications")
            XCTAssertTrue(dialog.canChooseFiles)
            XCTAssertFalse(dialog.allowsMultipleSelection)
            return URL(fileURLWithPath: Self.textEdit)
        }
        let then = Effect.Then(itemId: "file:/a.txt", action: "open-with")
        let chosen = await effects.chooseApp(Effect.Choose(then: then, prompt: "Open", from: "/Applications"))
        XCTAssertEqual(chosen, LauncherAnswers.Chosen.App(path: Self.textEdit, bundleId: "com.apple.TextEdit", name: "TextEdit"))
        XCTAssertFalse(controller.held)
        XCTAssertTrue(controller.isShown)

        effects.chooser = { _ in nil }
        let none = await effects.chooseApp(Effect.Choose(then: then))
        XCTAssertNil(none)
    }

    func testChooseFolder() async throws {
        controller.show()
        effects.chooser = { [unowned self] dialog in
            XCTAssertTrue(dialog.canChooseDirectories)
            XCTAssertFalse(dialog.canChooseFiles)
            XCTAssertEqual(dialog.prompt, "Use Folder")
            return self.folder
        }
        let chosen = await effects.chooseFolder(Effect.Choose(then: Effect.Then(itemId: "x"), prompt: "Use Folder"))
        XCTAssertEqual(chosen.map { URL(fileURLWithPath: $0).standardizedFileURL }, folder.standardizedFileURL)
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
