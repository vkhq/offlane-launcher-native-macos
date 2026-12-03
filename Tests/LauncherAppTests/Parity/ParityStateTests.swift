#if canImport(AppKit)
import LauncherKit
import XCTest

@testable import LauncherApp

/// The native views against the reference's states (fixtures/), one test
/// per state as each is built.
@MainActor
final class ParityStateTests: XCTestCase {
    static let art = Snapshot.repo.appendingPathComponent("Sources/LauncherApp/Resources/art.json")

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: Self.art) }
    }

    /// Nothing drawn: only the panel's tint over the backdrop.
    func testBackground() throws {
        try Snapshot.check("00-background", PanelTint())
    }

    /// The search row's probes; the list under it comes with the rows.
    static let searchProbes: Set<String> = ["search-row", "glyph", "field", "pin"]
    /// Everything under the search row, left out until the list is built.
    static let belowSearchRow = ParityRect(
        x: 0, y: Double(Tokens.Spacing.s16), w: Double(Tokens.Panel.width),
        h: Double(Tokens.Panel.height - Tokens.Spacing.s16)
    )

    func searchRow(_ name: String, keptOpen: Bool) throws {
        let fonts = try InterFonts(folder: FontSpikeTests.folder)
        let field = KeyField.search(fonts: fonts)
        let state = PanelState()
        state.keptOpen = keptOpen
        let result = try Snapshot.check(
            name, PanelView(field: field, state: state),
            required: { Self.searchProbes.contains($0) }, masks: [Self.belowSearchRow]
        )
        // Where the placeholder's and the glyph's ink lies, for lining text
        // up with the reference.
        guard let result else { return }
        let i = 4 * (2 * result.reference.width + 2)
        let tint = (result.reference.pixels[i], result.reference.pixels[i + 1], result.reference.pixels[i + 2])
        for (part, region) in [
            ("placeholder", ParityRect(x: 50, y: 14, w: 300, h: 36)),
            ("glyph", ParityRect(x: 10, y: 14, w: 34, h: 36)),
            ("pin", ParityRect(x: 700, y: 12, w: 44, h: 40)),
        ] {
            func ink(_ image: ParityImage) -> String {
                image.inkBounds(in: region, scale: result.scale, background: tint).map {
                    String(format: "(%.1f, %.1f, %.1f×%.1f)", $0.x, $0.y, $0.w, $0.h)
                } ?? "none"
            }
            SpikeLog.note(
                "\(name) \(part) ink: native \(ink(result.actual)), reference \(ink(result.reference))"
            )
            let native = result.actual.inkBounds(in: region, scale: result.scale, background: tint)
            let reference = result.reference.inkBounds(in: region, scale: result.scale, background: tint)
            XCTAssertEqual(native?.x ?? -1, reference?.x ?? -1, accuracy: 0.5, "\(name) \(part) ink x")
            XCTAssertEqual(native?.y ?? -1, reference?.y ?? -1, accuracy: 0.5, "\(name) \(part) ink y")
        }
        SpikeLog.note(
            "\(name) field: text inset \(field.textInset), baseline from top \(field.firstBaselineOffsetFromTop), "
                + "height \(field.intrinsicContentSize.height), frame \(field.frame)"
        )
    }

    /// The empty launcher's search row: glyph, field and placeholder.
    func testEmptySearchRow() throws {
        try searchRow("01-empty", keptOpen: false)
    }

    /// Kept open: the pin at the right of the field.
    func testKeptOpenSearchRow() throws {
        try searchRow("18-kept-open", keptOpen: true)
    }
}
#endif
