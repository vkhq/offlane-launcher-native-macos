import Foundation

/// The panel's parts, top to bottom: the search row, the list (a scroll
/// view of its own) and the bar at the bottom. The list ends where the bar
/// begins: nothing floats over it, so keeping a row in sight needs no
/// room left for the bar.
public enum PanelLayout {
    /// The search row's height.
    public static let searchRow = Double(Tokens.Spacing.s16)
    /// The bar at the bottom: what an action did, and the selected row's
    /// actions with their keys.
    public static let bar = Double(Tokens.Spacing.s10)
    /// A section's heading band.
    public static let heading = Double(Tokens.Spacing.s8)
    /// A row, and the calculator's answer.
    public static let row = Double(Tokens.Spacing.s9_5)
    public static let answerRow = Double(Tokens.Spacing.s14)
    /// Room under the last row, inside the scroll view.
    public static let listBottom = Double(Tokens.Spacing.s2)

    /// The list's visible height in a panel this tall.
    public static func viewport(panelHeight: Double) -> Double {
        max(0, panelHeight - searchRow - bar)
    }

    /// Where each row lies down the list.
    public static func geometry(_ sections: [ResultSection]) -> ListGeometry {
        ListGeometry(sections: sections, heading: heading, row: row, answerRow: answerRow, bottomPadding: listBottom)
    }

    /// The list's y (from its top, as shown, not scrolled) of a point
    /// `fromPanelTop` below the panel's top; nil outside the list.
    public static func listY(fromPanelTop y: Double, panelHeight: Double) -> Double? {
        let listY = y - searchRow
        guard listY >= 0, listY < viewport(panelHeight: panelHeight) else { return nil }
        return listY
    }
}
