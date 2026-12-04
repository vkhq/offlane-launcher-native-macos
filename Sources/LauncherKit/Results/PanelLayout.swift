import Foundation

/// The panel's parts, as the owner's design lays them out
/// (design/launcher-spec.md): the search bar at the top, the list under it
/// to the panel's bottom (a scroll view of its own), and over the list's
/// bottom the fade and, in it, the footer's pills. Keeping a row in sight
/// leaves the fade clear, and the list can scroll its last row out of it.
public enum PanelLayout {
    /// The search bar's height.
    public static let searchRow = Double(Design.Size.searchHeight)
    /// The fade over the list's bottom, and the footer in it: 36 pt pills,
    /// 8 pt above the panel's bottom.
    public static let fade = Double(Design.Size.fadeHeight)
    public static let bar = Double(Design.Size.footerHeight)
    public static let barBottom = Double(Design.Size.footerBottom)
    /// A section's header band.
    public static let heading = Double(Design.Size.headerHeight)
    /// A row, and the calculator's answer.
    public static let row = Double(Design.Size.rowHeight)
    public static let answerRow = Double(Design.Size.answerHeight)
    /// Room over the first heading or row, inside the scroll view.
    public static let listTop = Double(Design.Size.listTop)
    /// Room under the last row, inside the scroll view: the fade's, so the
    /// last row can be scrolled clear of it.
    public static let listBottom = fade

    /// The list's height in a panel this tall: all of it under the search
    /// bar (the fade and the footer float over its bottom).
    public static func viewport(panelHeight: Double) -> Double {
        max(0, panelHeight - searchRow)
    }

    /// How much of the list's bottom the fade covers: a selected row is
    /// kept above it.
    public static let covered = fade

    /// Where each row lies down the list.
    public static func geometry(_ sections: [ResultSection]) -> ListGeometry {
        ListGeometry(
            sections: sections, heading: heading, row: row, answerRow: answerRow, topPadding: listTop,
            bottomPadding: listBottom)
    }

    /// The list's y (from its top, as shown, not scrolled) of a point
    /// `fromPanelTop` below the panel's top; nil outside the list or over
    /// the footer's band.
    public static func listY(fromPanelTop y: Double, panelHeight: Double) -> Double? {
        let listY = y - searchRow
        guard listY >= 0, y < panelHeight - bar - barBottom else { return nil }
        return listY
    }
}
