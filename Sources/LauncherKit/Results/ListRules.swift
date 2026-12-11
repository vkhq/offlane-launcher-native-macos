import Foundation

/// The rules of the result list that are the launcher's own: what the
/// pointer and clicks do, and how far the list scrolls to keep the
/// selected row in sight.
public enum ListRules {
    /// A click runs the row, but a double click isn't a second, deliberate
    /// one for an item asked for twice or for a run.
    public static func clickRuns(_ item: Item, clickCount: Int) -> Bool {
        let once = item.confirm == true || item.does == "run"
        return !(once && clickCount > 1)
    }

    /// The scroll offset that brings `top..<bottom` (in the list's own
    /// coordinates) into view the least distance (a table view's
    /// `scrollRowToVisible`), leaving `paddingTop` and `paddingBottom` clear
    /// at its ends; kept within what the content allows.
    public static func scrollNearest(
        offset: Double, top: Double, bottom: Double, viewport: Double,
        content: Double, paddingTop: Double = 0, paddingBottom: Double = 0
    ) -> Double {
        var next = offset
        let shown = viewport - paddingTop - paddingBottom
        if top < offset + paddingTop || bottom - top > shown {
            next = top - paddingTop
        } else if bottom > offset + viewport - paddingBottom {
            next = bottom - (viewport - paddingBottom)
        }
        return clampScroll(next, viewport: viewport, content: content)
    }

    public static func clampScroll(_ offset: Double, viewport: Double, content: Double) -> Double {
        min(max(0, offset), max(0, content - viewport))
    }
}

/// Watches the pointer over the list: only a pointer that really moves
/// selects a row, not a row moving under a still pointer as the list
/// changes or scrolls.
public struct PointerWatch: Sendable {
    private var last: (x: Double, y: Double)?

    public init() {}

    /// The pointer is at this place on screen; true if it moved there.
    public mutating func moved(x: Double, y: Double) -> Bool {
        defer { last = (x, y) }
        guard let last else { return true }
        return last.x != x || last.y != y
    }

    /// The pointer is at this place while what is under it changes (rows
    /// arrive or move, the list scrolls, the panel shows): not a move, so a
    /// row that comes under a still pointer isn't selected by it.
    public mutating func still(x: Double, y: Double) { last = (x, y) }

    /// Nothing is known of the pointer: the next place counts as a move.
    public mutating func reset() { last = nil }
}

/// Where each row and heading lies down the list, for scrolling to the
/// selected row: sections one after another, a heading then its rows.
public struct ListGeometry: Equatable, Sendable {
    /// Each row's top and bottom, by its index across sections.
    public let rows: [ClosedRange<Double>]
    /// The list's height, its bottom padding included.
    public let height: Double

    public init(
        sections: [ResultSection], heading: Double, row: Double, answerRow: Double, cardRow: Double? = nil,
        topPadding: Double = 0, bottomPadding: Double
    ) {
        var y = topPadding
        var rows: [ClosedRange<Double>] = []
        for section in sections where !section.items.isEmpty {
            // A section without a heading has no band for it.
            if !section.heading.isEmpty { y += heading }
            for item in section.items {
                let h = RowLook.height(of: item, row: row, answerRow: answerRow, cardRow: cardRow ?? answerRow)
                rows.append(y...(y + h))
                y += h
            }
        }
        self.rows = rows
        height = rows.isEmpty ? 0 : y + bottomPadding
    }
}
