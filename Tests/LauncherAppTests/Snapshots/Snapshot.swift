#if canImport(AppKit)
import AppKit
import ImageIO
import LauncherKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import LauncherApp

/// The kit's panel look, named apart from `Snapshot.Look` (an appearance),
/// which shadows it inside `Snapshot`.
typealias KitLook = Look

/// Snapshot tests of the app's own look: a view drawn offscreen (@2x, in an
/// appearance, over the window background colour that appearance has, which
/// stands for the panel's material) and compared with its golden, an
/// earlier render of its own reviewed by eye
/// (`Tests/LauncherAppTests/Goldens/<name>-<look>.png`).
/// Not a comparison with the Electron page: that gate is retired.
///
/// Each render, the golden and their diff go to `SNAPSHOT_OUT` (default
/// .build/snapshots), the Mac build's `snapshots` artifact. With
/// `SNAPSHOT_RECORD=1` (the workflow's `record` input) a render becomes the
/// golden, written to the out folder's `goldens/` for committing.
@MainActor
enum Snapshot {
    /// An appearance a state is drawn in. (The high-contrast appearances
    /// can't be had offscreen: asked for by name, macOS draws the plain
    /// ones. The panel's own colours for Increase Contrast and Reduce
    /// Transparency are drawn by forcing them, `PanelLook.forced`.)
    enum Look: String, CaseIterable {
        case dark, light

        var name: NSAppearance.Name {
            switch self {
            case .dark: .darkAqua
            case .light: .aqua
            }
        }

        var appearance: NSAppearance? { NSAppearance(named: name) }

        /// The window background colour in this appearance, as 8-bit sRGB.
        var backdrop: (UInt8, UInt8, UInt8) {
            var rgb: (UInt8, UInt8, UInt8) = (0, 0, 0)
            (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
                if let c = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) {
                    func byte(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
                    rgb = (byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
                }
            }
            return rgb
        }
    }

    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static let goldens = repo.appendingPathComponent("Tests/LauncherAppTests/Goldens")
    /// The rows each state shows (the `shown` its fixture recorded).
    static let states = repo.appendingPathComponent("reference/shots")

    static var outFolder: URL {
        let given = ProcessInfo.processInfo.environment["SNAPSHOT_OUT"] ?? ""
        if given.isEmpty { return repo.appendingPathComponent(".build/snapshots") }
        return given.hasPrefix("/") ? URL(fileURLWithPath: given) : repo.appendingPathComponent(given)
    }

    static var recording: Bool { ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1" }

    static let scale = 2
    /// A channel off by more than this counts; at most this share may.
    static let threshold = 16
    static let allowedFraction = 0.002

    /// Renders `view` at `size` points, at `scale`, in `look`, over its
    /// backdrop.
    /// With `focus`, that field has the keys, and its caret is drawn
    /// where the text system has it.
    static func render<V: View>(_ view: V, size: CGSize, look: Look, focus: KeyField? = nil) throws -> ParityImage {
        let root = ZStack(alignment: .topLeading) { view }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        return try render(NSHostingView(rootView: root), size: size, look: look, focus: focus)
    }

    /// Renders an AppKit view the same way (a sheet's content).
    static func render(_ host: NSView, size: CGSize, look: Look, focus: KeyField? = nil) throws -> ParityImage {
        let appearance = try XCTUnwrap(look.appearance, "no appearance \(look.name.rawValue)")
        host.frame = CGRect(origin: .zero, size: size)
        let window = SnapshotWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.colorSpace = .sRGB
        window.appearance = appearance
        let backdrop = look.backdrop
        window.backgroundColor = NSColor(
            srgbRed: CGFloat(backdrop.0) / 255, green: CGFloat(backdrop.1) / 255, blue: CGFloat(backdrop.2) / 255, alpha: 1)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI finish laying out and drawing.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        if let focus {
            window.makeFirstResponder(focus)
            // The caret after what was typed, as typing leaves it, not the
            // whole text selected as taking the keys does.
            focus.currentEditor()?.selectedRange = NSRange(location: (focus.stringValue as NSString).length, length: 0)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        let wide = Int(size.width) * scale
        let high = Int(size.height) * scale
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .sRGB))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        if let focus { try drawCaret(of: focus, in: host, on: rep) }
        return try flatten(try XCTUnwrap(rep.cgImage), width: wide, height: high, backdrop: backdrop)
    }

    /// An image as sRGB RGBA8 over the opaque backdrop.
    static func flatten(
        _ image: CGImage, width: Int, height: Int, backdrop: (UInt8, UInt8, UInt8) = (0, 0, 0)
    ) throws -> ParityImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(red: CGFloat(backdrop.0) / 255, green: CGFloat(backdrop.1) / 255, blue: CGFloat(backdrop.2) / 255, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return ParityImage(width: width, height: height, pixels: pixels)
    }

    /// A golden as recorded: its own pixels, flattened over black (goldens
    /// are opaque, so nothing shows through).
    static func load(png url: URL) throws -> ParityImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "no image at \(url.path)")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try flatten(image, width: image.width, height: image.height)
    }

    static func write(_ image: ParityImage, to url: URL) throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(image.pixels) as CFData))
        let cg = try XCTUnwrap(CGImage(
            width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: image.width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "could not write \(url.path)")
    }

    /// Draws `view` and compares it with its golden `name`; fails where it is
    /// off, or when there is no golden yet (unless recording).
    static func check<V: View>(
        _ state: String, _ view: V, look: Look = .dark,
        size: CGSize = CGSize(width: KitLook.panelWidth, height: KitLook.panelHeight), focus: KeyField? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        try compare(state, try render(view, size: size, look: look, focus: focus), look: look, file: file, line: line)
    }

    /// The caret, which blinks on a timer and isn't in a view's cached
    /// drawing: a mark in the editor's caret ink, a point wide, over the
    /// rect the text system gives an input method for the insertion point
    /// (`firstRect(forCharacterRange:)`), so the picture shows where it is.
    static func drawCaret(of field: KeyField, in host: NSView, on rep: NSBitmapImageRep) throws {
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "the field has no editor to draw a caret for")
        let caret = try KeyFieldLine.caret(of: field)
        var rect = host.convert(field.convert(caret, to: nil), from: nil)
        if host.isFlipped { rect.origin.y = host.bounds.height - rect.maxY }
        rect.size.width = 1
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        editor.insertionPointColor.setFill()
        rect.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The same for an AppKit view, at its own size.
    static func check(
        _ state: String, _ view: NSView, look: Look = .dark, size: CGSize,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        try compare(state, try render(view, size: size, look: look), look: look, file: file, line: line)
    }

    static func compare(
        _ state: String, _ actual: ParityImage, look: Look, file: StaticString, line: UInt
    ) throws {
        let name = "\(state)-\(look.rawValue)"
        let out = outFolder
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try write(actual, to: out.appendingPathComponent("\(name).png"))
        if look == .dark { try sheet(state, actual, in: out) }
        let golden = goldens.appendingPathComponent("\(name).png")
        if recording {
            let recorded = out.appendingPathComponent("goldens")
            try FileManager.default.createDirectory(at: recorded, withIntermediateDirectories: true)
            try write(actual, to: recorded.appendingPathComponent("\(name).png"))
            return
        }
        guard FileManager.default.fileExists(atPath: golden.path) else {
            XCTFail("\(name): no golden; run the Mac build with record=true, review its snapshots artifact and commit goldens/\(name).png",
                    file: file, line: line)
            return
        }
        let expected = try load(png: golden)
        let diff = try PixelDiff.compare(actual: actual, reference: expected, threshold: threshold)
        try write(diff.diffImage, to: out.appendingPathComponent("\(name).diff.png"))
        XCTAssertLessThanOrEqual(
            diff.offFraction, allowedFraction,
            String(format: "%@: %.2f%% of pixels changed (largest %d/255); see %@.diff.png in the snapshots artifact",
                   name, diff.offFraction * 100, diff.largestDifference, name),
            file: file, line: line)
    }
}
extension Snapshot {
    /// Beside a state the Electron launcher was captured in (reference/shots,
    /// over its stand-in backdrop): the side-by-side sheet, Electron | native
    /// | difference, and the probe checks (positions and sizes ±1 pt, radii
    /// ±0.5 pt, colours ΔE < 2), for the snapshots artifact.
    static func sheet(_ state: String, _ native: ParityImage, in out: URL) throws {
        let shots = repo.appendingPathComponent("reference/shots")
        let png = shots.appendingPathComponent("\(state).png")
        guard FileManager.default.fileExists(atPath: png.path) else { return }
        let electron = try load(png: png)
        guard electron.width == native.width, electron.height == native.height else { return }
        let diff = try PixelDiff.compare(actual: native, reference: electron, threshold: threshold)
        let sheets = out.appendingPathComponent("sheets")
        try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        try write(ParityImage.sideBySide([electron, native, diff.diffImage]), to: sheets.appendingPathComponent("\(state).png"))
        let json = shots.appendingPathComponent("\(state).json")
        guard let data = try? Data(contentsOf: json) else { return }
        let shown = try? RecordedShot.load(json).shown
        let (form, errors) = Self.form(state)
        let probes = try ParityProbes(state: state, json: data, shown: shown, form: form, errors: errors)
        // Where the text lands, measured in both renders.
        let ink = try ParityProbes.ink(electron: electron, native: native, json: data, scale: 2)
        let checks = probes.checks + ink
        let failures = checks.filter { !$0.passes }
        var lines = ["\(state): \(checks.count) checks (\(ink.count) measured), \(failures.count) outside tolerance; "
            + String(format: "%.2f%% of pixels differ", diff.offFraction * 100)]
        for check in checks {
            lines.append(String(
                format: "%@ %@ %@: Electron %.2f, native %.2f, off %.2f (tolerance %.2f)",
                check.passes ? "ok  " : "OFF ", check.probe, check.what, check.electron, check.native,
                check.difference, check.tolerance))
        }
        try lines.joined(separator: "\n").appending("\n")
            .write(to: sheets.appendingPathComponent("\(state).probes.txt"), atomically: true, encoding: .utf8)
        // Every state's first line, together.
        let summary = sheets.appendingPathComponent("summary.txt")
        let before = (try? String(contentsOf: summary, encoding: .utf8)) ?? ""
        let kept = before.split(separator: "\n").filter { !$0.hasPrefix("\(state):") }.map(String.init)
        try (kept + [lines[0]] + failures.map { "  OFF \($0.probe) \($0.what): off \(String(format: "%.2f", $0.difference))" })
            .joined(separator: "\n").appending("\n").write(to: summary, atomically: true, encoding: .utf8)
    }

    /// A state's form and what its core said is wrong with it, from its
    /// fixture, if it is a form's.
    static func form(_ state: String) -> (Contract.FormView?, [String: String]) {
        let url = repo.appendingPathComponent("fixtures/\(state).json")
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONDecoder().decode(JSONValue.self, from: data))?.objectValue,
              let push: Contract.PushViewData = try? object["pushView"]?.decode(),
              case .form(let form) = push.view else { return (nil, [:]) }
        var errors: [String: String] = [:]
        for (key, value) in object["submit"]?.objectValue?["errors"]?.objectValue ?? [:] { errors[key] = value.stringValue ?? "" }
        return (form, errors)
    }
}

/// The window a snapshot is drawn in: backed at 2x whatever the screen,
/// so SwiftUI's layers (its text, shapes and images) are drawn at the
/// render's scale and not drawn at 1x and scaled up.
final class SnapshotWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }

    /// A launcher field gets the panel's editor, as in `LauncherPanel`.
    private lazy var keyFieldEditor: KeyFieldEditor = {
        let editor = KeyFieldEditor()
        editor.isFieldEditor = true
        editor.useLauncherCaret()
        return editor
    }()

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if object is KeyField { return keyFieldEditor }
        return super.fieldEditor(createFlag, for: object)
    }
}
#endif
