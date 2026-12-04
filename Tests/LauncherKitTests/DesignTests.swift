import Foundation
import Testing

@testable import LauncherKit

/// The owner's design (design/launcher-spec.md), as the generator wrote it.
@Suite struct DesignTests {
    static func close(_ a: RGBA, _ b: RGBA) -> Bool {
        abs(a.red - b.red) < 0.002 && abs(a.green - b.green) < 0.002 && abs(a.blue - b.blue) < 0.002
            && abs(a.alpha - b.alpha) < 0.0001
    }

    static func hex(_ value: Int, _ alpha: Double = 1) -> RGBA {
        RGBA(Double(value >> 16 & 0xff) / 255, Double(value >> 8 & 0xff) / 255, Double(value & 0xff) / 255, alpha)
    }

    @Test func thePanel() {
        #expect(Design.Size.panelWidth == 750 && Design.Size.panelHeight == 474)
        #expect(Design.Size.panelRadius == 14)
        #expect(Design.Size.backgroundBlur == 40)
        #expect(Self.close(Design.Color.panelFill.sRGB, Self.hex(0x1E1E20, 0.97)))
        #expect(Self.close(Design.Color.panelBorder.sRGB, Self.hex(0xFFFFFF, 0.1)))
        #expect(Design.Shadow.panel.y == 24 && Design.Shadow.panel.blur == 64 && Design.Shadow.panel.x == 0)
        #expect(Self.close(Design.Shadow.panel.color.sRGB, Self.hex(0, 0.55)))
    }

    @Test func theSearchBarAndKeycaps() {
        #expect(Design.Size.searchHeight == 60 && Design.Size.searchLeading == 15 && Design.Size.searchTrailing == 20)
        #expect(Design.Font.placeholder.size == 18 && Design.Font.placeholder.lineHeight == 21.09)
        #expect(Self.close(Design.Color.caret.sRGB, Self.hex(0xE5432A)))
        #expect(Design.Size.keycapHeight == 20 && Design.Size.keycapRadius == 5 && Design.Size.keycapPadding == 5)
        #expect(Design.Font.keycap.size == 12 && Design.Font.keycap.weight == 510)
        #expect(Self.close(Design.Color.keycapBorder.sRGB, Self.hex(0xFFFFFF, 0.22)))
    }

    @Test func rowsHeadersFadeAndFooter() {
        #expect(Design.Size.rowWidth == 734 && Design.Size.rowHeight == 38 && Design.Size.rowRadius == 8)
        // The spec's rows are 2 pt narrower than 750 less the list's padding:
        // the panel's 1 pt border on each side, as if it took room.
        #expect(Design.Size.rowWidth + 2 * Design.Size.listSide + 2 * Design.Size.panelBorder == Design.Size.panelWidth)
        #expect(Design.Font.title.size == 14 && Design.Font.title.lineHeight == 16.71)
        #expect(Self.close(Design.Color.selection.sRGB, Self.hex(0xFFFFFF, 0.08)))
        #expect(Self.close(Design.Color.draft.sRGB, Self.hex(0x5BC46B)))
        #expect(Design.Size.headerHeight == 33 && Design.Size.headerTop == 13 && Design.Size.headerBottom == 6)
        #expect(Design.Size.fadeTop + Design.Size.fadeHeight == Design.Size.panelHeight)
        #expect(Design.Gradient.bottomFade.map(\.location) == [0, 0.6, 1])
        #expect(Design.Gradient.bottomFade.map(\.color.sRGB.alpha) == [0, 0.92, 1])
        #expect(Design.Size.panelHeight - Design.Size.footerBottom - Design.Size.footerHeight == 430)
        #expect(Design.Size.pillRadius == Design.Size.pillHeight / 2)
        #expect(Design.Shadow.pill.y == 4 && Design.Shadow.pill.blur == 12)
    }

    /// SF Pro's weights on the system's scale.
    @Test func weights() {
        #expect(Design.Font.subtitle.systemWeight == 0)
        #expect(abs(Design.Font.primaryAction.systemWeight - 0.23) < 1e-9)
        #expect(Design.Font.title.systemWeight > 0.23 && Design.Font.title.systemWeight < 0.24)
        #expect(Design.Font.placeholder.extraLeading(natural: 21.5) == 0)
        #expect(abs(Design.Font.placeholder.extraLeading(natural: 20) - 1.09) < 1e-9)
    }
}
