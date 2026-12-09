/// A key the panel itself answers, whatever has the keys inside it.
public enum PanelKey: Sendable, Equatable {
    /// ⌘W: hides it.
    case close
    /// ⌘⇧L: keeps it open, or no longer.
    case keepOpen
    /// ⌘K: opens the action panel for the selected row, or closes it.
    case actions
    /// ⌘Q: swallowed, so it never quits from the panel (Esc puts it away;
    /// Offlane quits from the menu bar).
    case quit

    /// The key for a press: `key` is the character it types without
    /// modifiers (as the reference reads `event.key`); repeats do nothing.
    public init?(key: String, command: Bool, shift: Bool, option: Bool, control: Bool, isRepeat: Bool = false) {
        // ⌘ alone, or with ⇧ (as the reference's `commandOnly`).
        guard command, !option, !control else { return nil }
        // ⌘Q held down repeats: each repeat is swallowed too.
        if key.lowercased() == "q", !shift {
            self = .quit
            return
        }
        guard !isRepeat else { return nil }
        switch (key.lowercased(), shift) {
        case ("w", false): self = .close
        case ("l", true): self = .keepOpen
        case ("k", false): self = .actions
        default: return nil
        }
    }
}
