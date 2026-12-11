import Foundation

/// The panel's parts, as the Electron launcher lays them out
/// (LauncherApp.tsx): the search row at the top, the list under it to the
/// panel's bottom (a scroll view of its own, its bottom faded out), and
/// over the list's bottom the footer's pills. Keeping a row in sight
/// leaves it clear of the footer (scroll-pb-14), and the list can scroll
/// its last row out from under it (pb-14).
public enum PanelLayout {
    /// The search row's height.
    public static let searchRow = Double(Look.searchHeight)
    /// The footer's pills and the room under them.
    public static let bar = Double(Look.barHeight)
    public static let barBottom = Double(Look.footerBottom)
    /// A section's heading.
    public static let heading = Double(Look.headerHeight)
    /// A row, and the calculator's answer.
    public static let row = Double(Look.rowHeight)
    public static let answerRow = Double(Look.answerHeight)
    /// A calculation drawn as a card.
    public static let cardRow = Double(Look.calcCardHeight)
    /// Room over the first heading or row, inside the scroll view: none.
    public static let listTop = 0.0
    /// Room under the last row, inside the scroll view (pb-14 and pb-1).
    public static let listBottom = Double(Look.listBottom)

    /// The list's height in a panel this tall: all of it under the search
    /// row (the footer floats over its bottom).
    public static func viewport(panelHeight: Double) -> Double {
        max(0, panelHeight - searchRow)
    }

    /// How much of the list's bottom a selected row is kept above
    /// (scroll-pb-14).
    public static let covered = Double(Tokens.Spacing.s14)

    /// Where each row lies down the list.
    public static func geometry(_ sections: [ResultSection]) -> ListGeometry {
        ListGeometry(
            sections: sections, heading: heading, row: row, answerRow: answerRow, cardRow: cardRow, topPadding: listTop,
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
