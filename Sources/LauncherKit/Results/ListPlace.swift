import Foundation

/// Where the result list is scrolled to, and why: the Electron launcher's
/// `resultStack.ts` (`placeList`, `placedFromTop`) and `useListPlace.ts`.
///
/// Why the list is placed says how. From its top, its first heading whole,
/// only as it first draws, as a run's card comes or goes or the held file
/// changes, as the panel is shown again and as the field is cleared with
/// no row chosen; and after one of these, while only its rows change under
/// the same starting row (a run's rows coming after its card). Anything
/// else (text typed, a row the launcher moved the selection to, a move of
/// the person's by a key or the pointer, onto the starting row too) scrolls
/// it just far enough to show the selected row.
public struct ListPlace: Sendable, Equatable {
    /// What the list is placed for.
    public struct Why: Sendable, Equatable {
        /// The run cards and what is held above the rows (`shownKey`).
        public var shown: String
        /// Its rows, in short (`rowsKey`).
        public var rows: String
        public var query: String
        /// Counts the panel's shows: a new one is a reopen.
        public var opened: Int
        public var selected: Int
        public var selectedId: String?
        /// No row is chosen, so the selection is the starting row.
        public var free: Bool

        public init(
            shown: String, rows: String, query: String, opened: Int, selected: Int, selectedId: String?, free: Bool
        ) {
            self.shown = shown
            self.rows = rows
            self.query = query
            self.opened = opened
            self.selected = selected
            self.selectedId = selectedId
            self.free = free
        }
    }

    /// What is above the rows, in short: how many run cards there are, and
    /// what is held (`listShownKey`).
    public static func shownKey(cards: Int, held: String?) -> String { "\(cards)|\(held ?? "")" }

    /// The rows, in short: each section's heading, its number of rows and
    /// its first (`listRowsKey`).
    public static func rowsKey(_ sections: [ResultSection]) -> String {
        sections.map { "\($0.heading):\($0.items.count):\($0.items.first?.id ?? "")" }.joined(separator: "|")
    }

    /// Whether the list is placed from its top, by why it is placed, never
    /// by which row is selected (`placedFromTop`). `movedTo`: the row the
    /// person last moved the selection to since it was placed, if they
    /// have; `wasFromTop`: whether it was last placed from its top.
    public static func fromTop(before: Why?, now: Why, movedTo: Selection.Moved?, wasFromTop: Bool) -> Bool {
        let selection = before == nil || before?.selected != now.selected || before?.selectedId != now.selectedId
        if selection, let movedTo, movedTo.id == now.selectedId { return false }
        guard let before, before.shown == now.shown, before.opened == now.opened else { return true }
        if before.query != now.query { return now.query.isEmpty && now.free }
        return wasFromTop && now.free && before.free && before.selectedId == now.selectedId
    }

    /// What it was last placed for, and whether from its top.
    public private(set) var placedFor: Why?
    public private(set) var isFromTop = true

    public init() {}

    /// Placed for `why`: whether that is a change from what it was placed
    /// for (a change of height alone, or of nothing it is placed for,
    /// places it as it was). `movedTo` is let go of once taken.
    @discardableResult
    public mutating func take(_ why: Why, movedTo: Selection.Moved?) -> Bool {
        guard why != placedFor else { return false }
        isFromTop = Self.fromTop(before: placedFor, now: why, movedTo: movedTo, wasFromTop: isFromTop)
        placedFor = why
        return true
    }

    /// The list as it is when it is placed (`ListPlace` in the CSS page's
    /// terms): where it is scrolled, how tall it shows, how far it scrolls,
    /// what is kept clear under the selected row (the bar over the list's
    /// end), its headings, the selected row and its heading, and whether
    /// that row is its section's first.
    public struct Frame: Sendable, Equatable {
        public var top: Double
        public var height: Double
        public var max: Double
        public var below: Double
        public var headings: [ClosedRange<Double>]
        public var row: ClosedRange<Double>?
        public var heading: ClosedRange<Double>?
        public var first: Bool

        public init(
            top: Double, height: Double, max: Double, below: Double, headings: [ClosedRange<Double>],
            row: ClosedRange<Double>?, heading: ClosedRange<Double>?, first: Bool
        ) {
            self.top = top
            self.height = height
            self.max = max
            self.below = below
            self.headings = headings
            self.row = row
            self.heading = heading
            self.first = first
        }

        /// The list laid out as `geometry`, scrolled to `top`, `height`
        /// tall, scrolling `content` in all, with row `selected` selected.
        public init(
            geometry: ListGeometry, selected: Int, top: Double, height: Double, content: Double, below: Double
        ) {
            let has = geometry.rows.indices.contains(selected)
            let heading = has ? geometry.headingOf[selected].map { geometry.headings[$0] } : nil
            self.init(
                top: top, height: height, max: Swift.max(0, content - height), below: below,
                headings: geometry.headings, row: has ? geometry.rows[selected] : nil, heading: heading,
                first: has && heading != nil && geometry.firsts[selected])
        }
    }

    /// Where the list is scrolled to (`placeList`). From its top: at its
    /// top, its first heading whole; the selected row stays selected even
    /// below what is seen. Else the least scroll from where it is that
    /// shows the selected row clear of the bar, and its heading too when it
    /// is a section's first; and never with a heading cut at its top: the
    /// heading is shown whole, or scrolled past.
    public static func place(_ list: Frame, fromTop: Bool) -> Double {
        guard list.height > 0 else { return list.top }
        if fromTop { return 0 }
        guard let row = list.row else { return list.top }
        let least = Swift.max(0, row.upperBound + list.below - list.height)
        let most = Swift.max(0, list.first ? (list.heading?.lowerBound ?? row.lowerBound) : row.lowerBound)
        var at = Swift.max(0, Swift.min(Swift.max(list.top, least), most, list.max))
        if let cut = list.headings.first(where: { $0.lowerBound < at && at < $0.upperBound }) {
            at = cut.lowerBound >= least || cut.upperBound > list.max ? cut.lowerBound : cut.upperBound
        }
        return at
    }
}
