import Foundation

/// An item as a row draws it: the fields of the core's `LauncherItem`
/// (`Contract.LauncherItem`, generated) that the launcher draws or acts on by
/// itself, made from it with `init(_:)`.
public struct Item: Codable, Sendable, Equatable, Identifiable {
    /// An icon the core names by key: for an app or a file, its path, which
    /// the launcher draws from.
    public struct Icon: Codable, Sendable, Equatable {
        public let type: String
        public let key: String

        public init(type: String = "cached", key: String) {
            self.type = type
            self.key = key
        }
    }

    /// What a list view's side pane shows of it; a row shows its picture or
    /// colour in place of its tile.
    public struct Detail: Codable, Sendable, Equatable {
        public struct Entry: Codable, Sendable, Equatable {
            public let label: String
            public let value: String
        }
        public let text: String?
        /// A `data:` URL.
        public let image: String?
        /// A CSS colour the core has checked.
        public let colour: String?
        public let metadata: [Entry]?

        public init(text: String? = nil, image: String? = nil, colour: String? = nil, metadata: [Entry]? = nil) {
            self.text = text
            self.image = image
            self.colour = colour
            self.metadata = metadata
        }
    }

    /// How a calculation's lines are coloured, and the colour it names.
    public struct Calc: Codable, Sendable, Equatable {
        /// A run of a line's characters of one kind: number, unit, operator,
        /// connector (to, in, as, →: only in a card) or text.
        public struct Span: Codable, Sendable, Equatable {
            public let text: String
            public let kind: String

            public init(text: String, kind: String) {
                self.text = text
                self.kind = kind
            }
        }
        /// The calculation as a card: what was worked out beside its
        /// answer, and under each the unit's name in full where there is one.
        public struct Card: Codable, Sendable, Equatable {
            public let left: [Span]
            public let right: [Span]
            public let leftName: String?
            public let rightName: String?

            public init(left: [Span], right: [Span], leftName: String? = nil, rightName: String? = nil) {
                self.left = left
                self.right = right
                self.leftName = leftName
                self.rightName = rightName
            }
        }
        public let title: [Span]
        public let subtitle: [Span]
        /// One colour, or for a contrast the text's and then its ground's.
        public let swatch: [String]?
        public let card: Card?

        public init(title: [Span] = [], subtitle: [Span] = [], swatch: [String]? = nil, card: Card? = nil) {
            self.title = title
            self.subtitle = subtitle
            self.swatch = swatch
            self.card = card
        }
    }

    public let id: String
    public let source: String
    public let title: String
    public let subtitle: String?
    /// A quicklink's or script's icon, by its quicklink icon id.
    public let symbol: String?
    /// A file's kind: video, audio, image, pdf or file.
    public let kind: String?
    /// It is asked for twice.
    public let confirm: Bool?
    /// A clipboard copy's kind: text, link, colour or image.
    public let clip: String?
    /// The short name it goes by of its own (a snippet's keyword).
    public let alias: String?
    public let detail: Detail?
    public let folder: Bool?
    /// For a row offered for held files: what ↵ does with it.
    public let does: String?
    /// Why it can't be done now: shown dimmed.
    public let dimmed: String?
    public let icon: Icon?
    public let calc: Calc?
    /// What can be done to it, the first being what ↵ does.
    public let actions: [String]

    public init(
        id: String, source: String, title: String, subtitle: String? = nil, symbol: String? = nil,
        kind: String? = nil, confirm: Bool? = nil, clip: String? = nil, alias: String? = nil,
        detail: Detail? = nil, folder: Bool? = nil, does: String? = nil, dimmed: String? = nil,
        icon: Icon? = nil, calc: Calc? = nil, actions: [String] = []
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.kind = kind
        self.confirm = confirm
        self.clip = clip
        self.alias = alias
        self.detail = detail
        self.folder = folder
        self.does = does
        self.dimmed = dimmed
        self.icon = icon
        self.calc = calc
        self.actions = actions
    }
}

extension Item {
    /// The row's part of an item the core sent. Words this launcher doesn't
    /// know (a newer kind or action) are kept as they came.
    public init(_ item: Contract.LauncherItem) {
        self.init(
            id: item.id, source: item.source.rawValue, title: item.title, subtitle: item.subtitle,
            symbol: item.symbol, kind: item.kind?.rawValue, confirm: item.confirm, clip: item.clip?.rawValue,
            alias: item.alias,
            detail: item.detail.map { detail in
                Detail(
                    text: detail.text, image: detail.image, colour: detail.colour,
                    metadata: detail.metadata.map { Detail.Entry(label: $0.label, value: $0.value) })
            },
            folder: item.folder, does: item.does?.rawValue, dimmed: item.dimmed,
            icon: item.icon.map { Icon(type: $0.type, key: $0.key) },
            calc: item.calc.map { calc in
                Calc(
                    title: calc.title.map { Calc.Span(text: $0.text, kind: $0.kind.rawValue) },
                    subtitle: calc.subtitle.map { Calc.Span(text: $0.text, kind: $0.kind.rawValue) },
                    swatch: calc.swatch,
                    card: calc.card.map { card in
                        Calc.Card(
                            left: card.left.map { Calc.Span(text: $0.text, kind: $0.kind.rawValue) },
                            right: card.right.map { Calc.Span(text: $0.text, kind: $0.kind.rawValue) },
                            leftName: card.leftName, rightName: card.rightName)
                    })
            },
            actions: item.actions.map(\.rawValue))
    }
}

/// Rows under a heading, in the core's order; one with no rows isn't shown.
public struct ResultSection: Codable, Sendable, Equatable {
    public let heading: String
    public let items: [Item]

    public init(heading: String, items: [Item]) {
        self.heading = heading
        self.items = items
    }
}
