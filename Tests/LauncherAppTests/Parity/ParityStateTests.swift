#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The native views against the reference's states (fixtures/), one test
/// per state as each is built. The rows are the ones the reference page was
/// given (`shown` in each shot), as the core will send them.
@MainActor
final class ParityStateTests: XCTestCase {
    static let art = Snapshot.repo.appendingPathComponent("Sources/LauncherApp/Resources/art.json")

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: Self.art) }
        if TextFonts.shared == nil { TextFonts.shared = try InterFonts(folder: FontSpikeTests.folder) }
    }

    /// Nothing drawn: only the panel's tint over the backdrop.
    func testBackground() throws {
        try Snapshot.check("00-background", PanelTint())
    }

    /// Probes of what later steps draw, not asked for yet: none now.
    static func later(_ probe: String) -> Bool { false }

    static func shot(_ name: String) throws -> ReferenceShot {
        try ReferenceShot.load(Snapshot.referenceFolder.appendingPathComponent("\(name).json"))
    }

    /// The launcher in a reference state: the search row with what was
    /// typed, the list as it was given, scrolled as it was, the footer, and
    /// the ⌘K panel if it was open. Left out of the pixels: apps' and files'
    /// own icons, which the reference stands in for with lettered tiles
    /// (their places are still checked), where the ⌘K panel doesn't cover
    /// them.
    @discardableResult
    func launcher(_ name: String, keptOpen: Bool = false, inkOfField: Bool = true) throws -> KeyField {
        let shot = try Self.shot(name)
        let shown = try XCTUnwrap(shot.shown, "\(name): no `shown` in the reference; recapture it")
        let field = KeyField.search(fonts: TextFonts.shared)
        field.stringValue = shown.query
        let state = PanelState()
        state.keptOpen = keptOpen
        let results = ResultsModel()
        var rows = shown
        rows.actions = nil
        results.restore(rows)
        let actions = ActionPanelModel(fonts: TextFonts.shared)
        if let list = shown.actions { actions.show(list) }

        let named = shot.probes.named
        var masks: [ParityRect] = []
        let panel = named["action-panel"]?.rect
        for (index, item) in shown.rows.enumerated() where item.icon != nil {
            guard let rect = named["row-icon-\(index)"]?.rect else { continue }
            if let panel, rect.x + rect.w > panel.x, rect.y + rect.h > panel.y, rect.y < panel.y + panel.h { continue }
            masks.append(rect)
        }
        let result = try Snapshot.check(
            name, PanelView(field: field, state: state, results: results, actions: actions),
            required: { !Self.later($0) }, masks: masks
        )
        if inkOfField, let result {
            try fieldInk(name, result)
            if shown.actions != nil { try actionFieldInk(name, result) }
        }
        return field
    }

    /// Where the ⌘K field's text (typed or its placeholder) lies, against
    /// the reference's.
    func actionFieldInk(
        _ name: String,
        _ result: (actual: ParityImage, reference: ParityImage, scale: Double, backdrop: (UInt8, UInt8, UInt8))
    ) throws {
        let region = ParityRect(x: 430, y: 390, w: 300, h: 32)
        let menu = Tokens.Color.launcherMenu.sRGB
        let ground = (UInt8(menu.red * 255), UInt8(menu.green * 255), UInt8(menu.blue * 255))
        func ink(_ image: ParityImage) -> String {
            image.inkBounds(in: region, scale: result.scale, background: ground).map {
                String(format: "(%.1f, %.1f, %.1f×%.1f)", $0.x, $0.y, $0.w, $0.h)
            } ?? "none"
        }
        SpikeLog.note("\(name) action field ink: native \(ink(result.actual)), reference \(ink(result.reference))")
        let native = result.actual.inkBounds(in: region, scale: result.scale, background: ground)
        let reference = result.reference.inkBounds(in: region, scale: result.scale, background: ground)
        XCTAssertEqual(native?.x ?? -1, reference?.x ?? -1, accuracy: 0.5, "\(name) action field ink x")
        XCTAssertEqual(native?.y ?? -1, reference?.y ?? -1, accuracy: 0.5, "\(name) action field ink y")
    }

    /// Where the field's text, the glyph's and the pin's ink lies, against
    /// the reference's: text placed by AppKit's cell is checked by its ink.
    func fieldInk(
        _ name: String,
        _ result: (actual: ParityImage, reference: ParityImage, scale: Double, backdrop: (UInt8, UInt8, UInt8))
    ) throws {
        let i = 4 * (2 * result.reference.width + 2)
        let tint = (result.reference.pixels[i], result.reference.pixels[i + 1], result.reference.pixels[i + 2])
        for (part, region) in [
            ("field text", ParityRect(x: 50, y: 14, w: 300, h: 36)),
            ("glyph", ParityRect(x: 10, y: 14, w: 34, h: 36)),
            ("pin", ParityRect(x: 700, y: 12, w: 44, h: 40)),
        ] {
            func ink(_ image: ParityImage) -> String {
                image.inkBounds(in: region, scale: result.scale, background: tint).map {
                    String(format: "(%.1f, %.1f, %.1f×%.1f)", $0.x, $0.y, $0.w, $0.h)
                } ?? "none"
            }
            SpikeLog.note("\(name) \(part) ink: native \(ink(result.actual)), reference \(ink(result.reference))")
            let native = result.actual.inkBounds(in: region, scale: result.scale, background: tint)
            let reference = result.reference.inkBounds(in: region, scale: result.scale, background: tint)
            XCTAssertEqual(native?.x ?? -1, reference?.x ?? -1, accuracy: 0.5, "\(name) \(part) ink x")
            XCTAssertEqual(native?.y ?? -1, reference?.y ?? -1, accuracy: 0.5, "\(name) \(part) ink y")
        }
    }

    /// Nothing typed: pinned items, suggestions, the commands and a hint.
    func testEmpty() throws { try launcher("01-empty") }
    /// "saf": an app, commands and the fallbacks.
    func testApps() throws { try launcher("02-saf") }
    /// "rep": apps, then Files.
    func testAppsThenFiles() throws { try launcher("03-rep") }
    /// The calculator's answer, large.
    func testCalculator() throws { try launcher("04-calc") }
    /// ⌘ held: ⌘1…⌘9 in the kind's place.
    func testCommandHeld() throws { try launcher("05-command-held") }
    /// Alias capsules.
    func testAliases() throws { try launcher("06-aliases") }
    /// A dimmed row.
    func testDimmed() throws { try launcher("07-dimmed") }
    /// Clipboard rows: text, link, a picture and a colour showing themselves.
    func testClipboard() throws { try launcher("08-clipboard") }
    /// Only the fallbacks.
    func testNoResults() throws { try launcher("09-no-results") }
    /// The centred words for a file search not yet typed.
    func testFilesName() throws { try launcher("10-files-name") }
    /// A note from the file search.
    func testFilesNote() throws { try launcher("11-files-note") }
    /// After an action: the rows stay (the note in the footer is a later step).
    func testToast() throws { try launcher("12-toast") }
    /// A file's row selected.
    func testFileSelected() throws { try launcher("13-footer-secondary") }
    /// ⌘K: the action panel for an app.
    func testActions() throws { try launcher("14-actions") }
    /// ⌘K filtered by what is typed in its field.
    func testActionsFiltered() throws { try launcher("15-actions-filtered") }
    /// ⌘K: a destructive action waiting for its second ↵.
    func testActionsConfirm() throws { try launcher("16-actions-confirm") }
    /// ⌘K: nothing matches.
    func testActionsNone() throws { try launcher("17-actions-none") }
    /// Kept open: the pin at the right of the field.
    func testKeptOpen() throws { try launcher("18-kept-open", keptOpen: true) }
    /// Scrolled part way: the fade over the last 15%.
    func testFade() throws { try launcher("26-fade") }
    /// 30 rows, the 22nd selected and scrolled to.
    func testScrolled() throws { try launcher("27-scrolled") }

    /// Every row picture in art.json, in the reference's cells.
    func testTileSheet() throws { try sheet("24-tiles") }
    /// Every line icon and ⌘K glyph.
    func testIconSheet() throws { try sheet("25-line-icons") }

    func sheet(_ name: String) throws {
        let shot = try Self.shot(name)
        let cells = shot.probes.named.filter { $0.key.hasPrefix("cell-") }
            .sorted { Int($0.key.dropFirst(5))! < Int($1.key.dropFirst(5))! }
            .map { (probe: $0.key, key: $0.value.cell ?? "", rect: $0.value.rect) }
        XCTAssertGreaterThan(cells.count, 50)
        let view = ZStack(alignment: .topLeading) {
            PanelTint()
            ForEach(cells, id: \.probe) { cell in
                SheetCell(key: cell.key)
                    .frame(width: cell.rect.w, height: cell.rect.h)
                    .probe(cell.probe)
                    .padding(.leading, cell.rect.x)
                    .padding(.top, cell.rect.y)
            }
        }
        try Snapshot.check(name, view)
    }
}

/// One picture of a contact sheet, by its key: `group/id` for a row picture,
/// `icon/Name` for a line icon, `glyph/id` for a ⌘K glyph.
struct SheetCell: View {
    let key: String

    var body: some View {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        switch parts.first {
        case "icon": LineIcon(name: parts[1], size: Tokens.Spacing.s4)
        case "glyph": ActionGlyph(id: parts[1])
        default: RowPicture(picture: .tile(group: parts[0], id: parts.count > 1 ? parts[1] : ""))
        }
    }
}

extension ParityRect {
    func grown(by d: CGFloat) -> ParityRect {
        ParityRect(x: x - d, y: y - d, w: w + 2 * d, h: h + 2 * d)
    }
}
#endif
