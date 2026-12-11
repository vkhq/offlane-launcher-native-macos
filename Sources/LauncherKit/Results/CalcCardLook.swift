import Foundation

/// A calculation the core gives a card, as the Electron launcher draws it
/// (ResultList.tsx's CalcCardView, calcSpans.ts): what was worked out on
/// the left, the answer on the right, a pill under each naming its unit.
/// The card only says how the row is drawn, never what it says.
public struct CalcCardShown: Equatable, Sendable {
    public let left: [Item.Calc.Span]
    public let right: [Item.Calc.Span]
    public let leftName: String?
    public let rightName: String?

    /// Whether the halves have pills: where either has a name, both keep
    /// the room, so their text stays level.
    public var pills: Bool { leftName != nil || rightName != nil }
}

public enum CalcCardLook {
    /// The card an item is drawn as, or nil where it stays a row
    /// (calcSpans.ts's `cardOf`): both halves parts of known kinds, the
    /// answer joined the row's title, and what was worked out its subtitle
    /// or the start of it, where the subtitle says more after a space (the
    /// day a money answer's rates are from). A name is shown only where it
    /// is a short line of words.
    public static func card(of item: Item) -> CalcCardShown? {
        guard let card = item.calc?.card,
              let left = RowLook.parts(card.left), let right = RowLook.parts(card.right),
              !left.isEmpty, !right.isEmpty,
              joined(right) == item.title else { return nil }
        let said = joined(left)
        let subtitle = item.subtitle ?? ""
        let whole = said == subtitle
            || (!trimmed(said).isEmpty && subtitle.hasPrefix(said)
                && subtitle.dropFirst(said.count).first?.isWhitespace == true)
        guard whole else { return nil }
        return CalcCardShown(left: left, right: right, leftName: name(card.leftName), rightName: name(card.rightName))
    }

    /// The longest name a unit's pill shows.
    static let maxName = 48

    nonisolated(unsafe) private static let namePattern = try! NSRegularExpression(
        pattern: "^[\\p{L}\\p{M}][\\p{L}\\p{M} .'\u{2019}&()-]*$")

    /// A unit's name in full, if it is one to show: a short line of words.
    static func name(_ value: String?) -> String? {
        guard let value else { return nil }
        let name = trimmed(value)
        guard !name.isEmpty, name.utf16.count <= maxName,
              namePattern.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil else { return nil }
        return name
    }

    /// What VoiceOver says for a card, as one (calcSpans.ts's `cardLabel`):
    /// "6 Feet to meter equals 1.8288 Meters". Each amount is read with its
    /// unit's name in full, the words after the connector as written.
    public static func label(_ card: CalcCardShown) -> String {
        let joint = card.left.firstIndex { $0.kind == "connector" }
        let from = joint.map { Array(card.left[..<$0]) } ?? card.left
        let to = joint.map { trimmed(joined(Array(card.left[$0...]))) } ?? ""
        let left = [spoken(from, card.leftName), to].filter { !$0.isEmpty }.joined(separator: " ")
        return "\(left) equals \(spoken(card.right, card.rightName))"
    }

    /// An amount read with its unit's name in full ("6 Feet" for "6 ft");
    /// parts that are no single amount with a unit are read as they are.
    static func spoken(_ spans: [Item.Calc.Span], _ name: String?) -> String {
        let text = trimmed(joined(spans))
        guard let name, let number = spans.firstIndex(where: { $0.kind == "number" }) else { return text }
        let rest = spans[(number + 1)...].filter { !trimmed($0.text).isEmpty }
        guard !rest.isEmpty, rest.allSatisfy({ $0.kind == "unit" }) else { return text }
        return "\(trimmed(joined(Array(spans[...number])))) \(name)"
    }

    /// How large a half draws its text: as large as the card's own size
    /// while it fits, then smaller, down to the least; past that it ends
    /// with "…".
    public enum TextSize: String, Equatable, Sendable {
        case large, middle, least
    }

    /// The most characters a half shows at each size before it goes down
    /// to the next (calcSpans.ts's `CARD_TEXT_FITS`).
    public static let fitsLarge = 18
    public static let fitsMiddle = 22

    /// The size a half draws its text at, by how long it is.
    public static func textSize(_ spans: [Item.Calc.Span]) -> TextSize {
        let length = joined(spans).unicodeScalars.count
        if length <= fitsLarge { return .large }
        if length <= fitsMiddle { return .middle }
        return .least
    }

    /// How a part of a card's half is coloured: amounts and units in the
    /// ink colour, the connector soft, operators in theirs.
    public static func colour(_ kind: String) -> RowLook.SpanColour {
        switch RowLook.spanColours[kind] ?? .line {
        case .unit: return .line
        case let other: return other
        }
    }

    static func joined(_ spans: [Item.Calc.Span]) -> String { spans.map(\.text).joined() }

    /// JavaScript's `trim`: white space and line ends at either end.
    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
