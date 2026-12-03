import Foundation

/// What the footer shows: a note at the left (what an action did), and in
/// the pill at the right each label with its keys ("Open Application" ↵,
/// "Reveal in Finder" ⌘↵, "Actions" ⌘K). The labels are the core's (they
/// name the selected item's actions); the reference capture records the
/// same (`shown.footer`).
public struct FooterShown: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let label: String
        public let keys: [String]

        public init(label: String, keys: [String]) {
            self.label = label
            self.keys = keys
        }
    }

    /// The note at the left, if any.
    public var said: String?
    /// The pill's labels in order; none, no pill.
    public var entries: [Entry]

    public init(said: String? = nil, entries: [Entry] = []) {
        self.said = said
        self.entries = entries
    }
}

/// Where the footer's parts go (the reference's Footer.tsx): a bar along the
/// bottom, `px-2 pb-2`, the note's pill at the left, the actions' pill at the
/// right, `gap-3` between them. In the actions' pill (`pl-3.5 pr-2.5`, a
/// 1 pt line), items `gap-1` apart: the first label (`mr-1`, at most
/// 240 pt), each later label `ml-3 mr-1` (at most 176 pt, but the last,
/// "Actions", whole), each key an 18 pt cap.
public struct FooterLayout: Equatable, Sendable {
    public struct Box: Equatable, Sendable {
        public let x: Double
        public let width: Double
    }

    public struct Label: Equatable, Sendable {
        /// The label's box (its width cut to its limit).
        public let box: Box
        public let keys: [Box]
    }

    public static let height = Double(Tokens.Spacing.s9)
    public static let key = Double(Tokens.Spacing.s4_5)
    public static let border = Double(Tokens.BorderWidth.px1)
    public static let edge = Double(Tokens.Spacing.s2)
    public static let gap = Double(Tokens.Spacing.s3)
    public static let itemGap = Double(Tokens.Spacing.s1)
    public static let leading = Double(Tokens.Spacing.s3_5)
    public static let trailing = Double(Tokens.Spacing.s2_5)
    public static let labelAfter = Double(Tokens.Spacing.s1)
    public static let labelBefore = Double(Tokens.Spacing.s3)
    public static let firstLimit = Double(Tokens.Spacing.s60)
    public static let laterLimit = Double(Tokens.Spacing.s44)
    /// The note's pill's padding each side (`px-3.5`).
    public static let saidPadding = Double(Tokens.Spacing.s3_5)

    /// The actions' pill, if any.
    public let pill: Box?
    public let labels: [Label]
    /// The note's pill, if any, and its text's box.
    public let said: Box?
    public let saidText: Box?

    /// - Parameters:
    ///   - width: the panel's width.
    ///   - labels: each label's whole width and how many keys follow it.
    ///   - said: the note's whole width, if there is one.
    public init(width: Double, labels: [(width: Double, keys: Int)], said: Double?) {
        var placed: [(box: Box, keys: [Box])] = []
        var pillWidth = 0.0
        if !labels.isEmpty {
            // Laid out from the pill's left edge, then moved right.
            var x = Self.border + Self.leading
            for (index, label) in labels.enumerated() {
                let last = index == labels.count - 1
                let limit = index == 0 ? Self.firstLimit : (last ? .infinity : Self.laterLimit)
                if index > 0 { x += Self.labelBefore }
                let box = Box(x: x, width: min(label.width, limit))
                x += box.width + Self.labelAfter
                var keys: [Box] = []
                for _ in 0..<label.keys {
                    x += Self.itemGap
                    keys.append(Box(x: x, width: Self.key))
                    x += Self.key
                }
                placed.append((box, keys))
                if !last { x += Self.itemGap }
            }
            pillWidth = x + Self.trailing + Self.border
        }
        let pillX = width - Self.edge - pillWidth
        pill = labels.isEmpty ? nil : Box(x: pillX, width: pillWidth)
        self.labels = placed.map { label in
            Label(
                box: Box(x: pillX + label.box.x, width: label.box.width),
                keys: label.keys.map { Box(x: pillX + $0.x, width: $0.width) }
            )
        }
        if let said {
            // `min-w-0`: the note gives way to the pill.
            let room = (labels.isEmpty ? width - 2 * Self.edge : pillX - Self.gap - Self.edge)
            let whole = said + 2 * (Self.saidPadding + Self.border)
            let w = max(0, min(whole, room))
            self.said = Box(x: Self.edge, width: w)
            self.saidText = Box(
                x: Self.edge + Self.border + Self.saidPadding,
                width: max(0, w - 2 * (Self.saidPadding + Self.border))
            )
        } else {
            self.said = nil
            saidText = nil
        }
    }
}
