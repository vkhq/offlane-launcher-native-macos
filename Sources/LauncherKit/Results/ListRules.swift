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

/// The rows the list builds as views: those reaching into the band from
/// `margin` over what shows to `margin` under it, and the room the rows
/// above and below them take, kept as space so the list keeps its height
/// and every row its place. A row that starts a section with a heading is
/// built with its heading; the headings of rows not built are in the room.
///
/// A long answer (the empty query's suggestions and commands are 145 rows)
/// is never built whole: an answer costs what the rows in sight cost,
/// whatever came before it, and scrolling builds the rows coming into the
/// band and lets go of those leaving it, a few at a time.
public struct ListWindow: Equatable, Sendable {
    /// The rows built, by their index across sections.
    public var rows: Range<Int>
    /// The room over the first row built (or its heading).
    public var above: Double
    /// The room under the last row built, down to the last row's bottom.
    public var below: Double

    public init(rows: Range<Int> = 0..<0, above: Double = 0, below: Double = 0) {
        self.rows = rows
        self.above = above
        self.below = below
    }

    /// The window over `sections` laid out as `geometry`, scrolled to
    /// `top`, showing `viewport` points, with `margin` built beyond what
    /// shows above and below.
    public static func of(
        _ sections: [ResultSection], geometry: ListGeometry, heading: Double, top: Double, viewport: Double,
        margin: Double, topPadding: Double = 0
    ) -> ListWindow {
        let rows = geometry.rows
        guard !rows.isEmpty else { return ListWindow() }
        let from = top - margin
        let to = top + viewport + margin
        // The first row whose bottom reaches below the band's top, and the
        // first after it whose top is at or past the band's bottom.
        var lower = rows.firstIndex { $0.upperBound > from } ?? rows.count - 1
        var upper = rows[lower...].firstIndex { $0.lowerBound >= to } ?? rows.count
        if upper <= lower { upper = lower + 1 }
        lower = min(lower, rows.count - 1)
        // Where each section's rows start, sections without rows left out
        // as the geometry leaves them out.
        var heads: Set<Int> = []
        var index = 0
        for section in sections where !section.items.isEmpty {
            if !section.heading.isEmpty { heads.insert(index) }
            index += section.items.count
        }
        let first = rows[lower].lowerBound - (heads.contains(lower) ? heading : 0)
        return ListWindow(
            rows: lower..<upper, above: max(0, first - topPadding),
            below: max(0, rows[rows.count - 1].upperBound - rows[upper - 1].upperBound))
    }

    /// Whether the row at `index` is built.
    public func contains(_ index: Int) -> Bool { rows.contains(index) }

    /// Whether the rows built cover the band from `slack` over what shows
    /// (scrolled to `top`, `viewport` tall) to `slack` under it, within the
    /// list's rows (`rowsEnd` the last row's bottom): scrolling that stays
    /// covered moves no window, so the list is built again only every so
    /// often, a few screens at once, not at each row crossed.
    public func covers(top: Double, viewport: Double, slack: Double, rowsEnd: Double, topPadding: Double = 0) -> Bool {
        guard !rows.isEmpty else { return rowsEnd <= topPadding }
        let builtTop = topPadding + above
        let builtBottom = rowsEnd - below
        let from = max(topPadding, top - slack)
        let to = min(rowsEnd, top + viewport + slack)
        return builtTop <= from && builtBottom >= to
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
    /// Each section's heading, top to bottom.
    public let headings: [ClosedRange<Double>]
    /// For each row, by its index, its section's heading, by its index in
    /// `headings`, if its section has one.
    public let headingOf: [Int?]
    /// For each row, by its index, whether it is its section's first.
    public let firsts: [Bool]

    public init(
        sections: [ResultSection], heading: Double, row: Double, answerRow: Double, cardRow: Double? = nil,
        topPadding: Double = 0, bottomPadding: Double
    ) {
        var y = topPadding
        var rows: [ClosedRange<Double>] = []
        var headings: [ClosedRange<Double>] = []
        var headingOf: [Int?] = []
        var firsts: [Bool] = []
        for section in sections where !section.items.isEmpty {
            // A section without a heading has no band for it.
            var at: Int?
            if !section.heading.isEmpty {
                at = headings.count
                headings.append(y...(y + heading))
                y += heading
            }
            for (index, item) in section.items.enumerated() {
                let h = RowLook.height(of: item, row: row, answerRow: answerRow, cardRow: cardRow ?? answerRow)
                rows.append(y...(y + h))
                headingOf.append(at)
                firsts.append(index == 0)
                y += h
            }
        }
        self.rows = rows
        self.headings = headings
        self.headingOf = headingOf
        self.firsts = firsts
        height = rows.isEmpty ? 0 : y + bottomPadding
    }
}
