import Foundation

/// Where a row's parts go along it, as CSS flexbox lays out the reference's
/// row: the picture, the title, the subtitle, the alias capsule, then the
/// kind cell pushed to the right edge, `gap` apart inside `padding`. One
/// part gives way when they don't fit: the title, or for a file's row the
/// subtitle, its title held to 70% of the row.
public struct RowLayout: Equatable, Sendable {
    /// A part's left edge and width, from the row's left.
    public struct Span: Equatable, Sendable {
        public let x: Double
        public let width: Double
    }

    public let picture: Span
    public let title: Span
    public let subtitle: Span?
    public let alias: Span?
    public let kind: Span

    /// - Parameters:
    ///   - width: the row's width.
    ///   - padding: inside the row, each side.
    ///   - gap: between parts.
    ///   - picture: the picture's width in the flow.
    ///   - title, subtitle, alias, kind: the width each would take, whole
    ///     (alias and kind with their own padding).
    ///   - titleLeads: a file's row (`RowLook.titleLeads`).
    ///   - titleShare: the most of the row a leading title takes (70%).
    public init(
        width: Double, padding: Double, gap: Double, picture: Double,
        title: Double, subtitle: Double?, alias: Double?, kind: Double,
        titleLeads: Bool, titleShare: Double = 0.7
    ) {
        let inner = width - 2 * padding
        var title = title
        var subtitle = subtitle
        if titleLeads { title = min(title, inner * titleShare) }
        let parts = [picture, title, subtitle, alias, kind].compactMap { $0 }
        let used = parts.reduce(0, +) + gap * Double(parts.count - 1)
        let over = used - inner
        if over > 0 {
            if titleLeads, let wide = subtitle {
                subtitle = max(0, wide - over)
            } else {
                title = max(0, title - over)
            }
        }
        var x = padding
        func place(_ w: Double) -> Span {
            defer { x += w + gap }
            return Span(x: x, width: w)
        }
        self.picture = place(picture)
        self.title = place(title)
        self.subtitle = subtitle.map(place)
        self.alias = alias.map(place)
        // ml-auto: the kind cell keeps to the right edge.
        self.kind = Span(x: max(x, padding + inner - kind), width: kind)
    }
}

/// The rules of the result list that are the launcher's own: what the
/// pointer and clicks do, and how far the list scrolls to keep the
/// selected row in sight (ResultList.tsx and LauncherApp.tsx).
public enum ListRules {
    /// A click runs the row, but a double click isn't a second, deliberate
    /// one for an item asked for twice or for a run.
    public static func clickRuns(_ item: Item, clickCount: Int) -> Bool {
        let once = item.confirm == true || item.does == "run"
        return !(once && clickCount > 1)
    }

    /// The scroll offset that brings `top..<bottom` (in the list's own
    /// coordinates) into view the least distance, as
    /// `scrollIntoView({ block: 'nearest' })` does with the scroller's
    /// `scroll-padding-bottom`; kept within what the content allows.
    public static func scrollNearest(
        offset: Double, top: Double, bottom: Double, viewport: Double,
        content: Double, paddingTop: Double = 0, paddingBottom: Double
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

    /// The pointer left, or the panel hid: the next place counts as a move.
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
        sections: [ResultSection], heading: Double, row: Double, answerRow: Double,
        bottomPadding: Double
    ) {
        var y = 0.0
        var rows: [ClosedRange<Double>] = []
        for section in sections where !section.items.isEmpty {
            y += heading
            for item in section.items {
                let h = RowLook.isAnswer(item) ? answerRow : row
                rows.append(y...(y + h))
                y += h
            }
        }
        self.rows = rows
        height = rows.isEmpty ? 0 : y + bottomPadding
    }
}
