import Foundation

/// A form's choice menu (form/Menu.tsx): the options the core sent,
/// narrowed by what is typed in its filter (each label, as the launcher
/// compares text, containing it), one of them active, and how big its
/// window is. Choosing still goes to the core with the form.
public struct ChoiceMenu: Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public let value: String
        public let label: String
        /// Shown at the right, and ruled off from what follows.
        public let note: String?
        /// Its picture (an app's icon) before its label, if the options have
        /// pictures (Dropdown.tsx's AppPicture).
        public let picture: Picture?

        public init(value: String, label: String, note: String? = nil, picture: Picture? = nil) {
            self.value = value
            self.label = label
            self.note = note
            self.picture = picture
        }
    }

    /// An option's picture: an icon the core keys (`launcher.icons`), one it
    /// sent as a URL, the plain grid of the empty choice, or only its room.
    public enum Picture: Equatable, Sendable {
        case key(String)
        case url(String)
        case plain
        case room

        /// For a form's option, when any of its options has an icon (then
        /// each has room for one); nil when none has.
        public static func of(_ option: Contract.FormOption, among options: [Contract.FormOption]) -> Picture? {
            guard options.contains(where: { $0.iconKey != nil || $0.iconUrl != nil }) else { return nil }
            if let key = option.iconKey { return .key(key) }
            if let url = option.iconUrl { return .url(url) }
            return option.value.isEmpty ? .plain : .room
        }
    }

    public let options: [Option]
    public private(set) var filter = ""
    public private(set) var active: Int

    public init(options: [Option], value: String?) {
        self.options = options
        active = max(0, options.firstIndex { $0.value == value } ?? 0)
    }

    /// The options shown for the filter.
    public var shown: [Option] {
        let needle = MenuKeyEffect.fold(filter.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return options }
        return options.filter { MenuKeyEffect.fold($0.label).contains(needle) }
    }

    /// What is typed changed: the first shown is active.
    public mutating func type(_ text: String) {
        filter = text
        active = 0
    }

    /// ↑ or ↓, round from one end to the other.
    public mutating func move(_ step: Int) {
        let count = shown.count
        guard count > 0 else { return }
        active = ((active + step) % count + count) % count
    }

    public mutating func activate(_ index: Int) {
        if shown.indices.contains(index) { active = index }
    }

    /// The option ↵ takes, if any is shown.
    public var chosen: Option? {
        let shown = self.shown
        return shown.indices.contains(active) ? shown[active] : nil
    }

    /// Whether a rule follows the option at this index.
    public func ruled(_ index: Int) -> Bool {
        let shown = self.shown
        return shown.indices.contains(index) && shown[index].note != nil && index < shown.count - 1
    }

    /// How tall it wants to be: the filter, the padding, its rows (or "No
    /// results") and rules; at most `Look.choiceMaxHeight`.
    public var height: Double {
        let shown = self.shown
        let rows = shown.isEmpty ? Double(Look.choiceNone) : Double(shown.count) * Double(Look.choiceRow)
        let rules = Double(shown.dropLast().filter { $0.note != nil }.count) * Double(Look.choiceRule)
        return min(
            Double(Look.choiceMaxHeight),
            Double(Look.choiceSearch) + 2 * Double(Look.choicePadding) + rows + rules)
    }

    /// The top of the row at this index in the list, from its padding's top.
    public func rowTop(_ index: Int) -> Double {
        let shown = self.shown
        var top = Double(Look.choicePadding)
        for i in 0..<min(index, shown.count) {
            top += Double(Look.choiceRow) + (ruled(i) ? Double(Look.choiceRule) : 0)
        }
        return top
    }

    /// Where its window goes (useMenuWindow.ts), in a flipped space with y
    /// down from the screen's top: under `anchor` by the gap, as wide as it
    /// with the gap shared either side, or narrow and at its right; as tall
    /// as wanted while the screen has room, never under its least.
    public static func frame(
        anchor: (x: Double, y: Double, width: Double, height: Double), wide: Bool, wanted: Double,
        screenBottom: Double
    ) -> (x: Double, y: Double, width: Double, height: Double) {
        let gap = Double(Look.choiceGap)
        let width = wide ? anchor.width + gap : Double(Look.choiceNarrow)
        let x = wide ? anchor.x - gap / 2 : anchor.x + anchor.width - width
        let y = anchor.y + anchor.height + gap
        let room = max(Double(Look.choiceMinRoom), screenBottom - y - gap)
        return (x, y, width, min(wanted, room))
    }
}
