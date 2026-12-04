import Foundation

extension Item {
    /// The same row, dimmed for `reason` (or not dimmed, for nil).
    public func dimmed(_ reason: String?) -> Item {
        Item(
            id: id, source: source, title: title, subtitle: subtitle, symbol: symbol, kind: kind, confirm: confirm,
            clip: clip, alias: alias, detail: detail, folder: folder, does: does, dimmed: reason, icon: icon,
            actions: actions)
    }
}

/// What the launcher shows while the core is away: every row dimmed, and a
/// note in the footer, until the connection is back and the rows are
/// fetched again. The words are a placeholder until the core's plan fixes
/// them.
public enum CoreAway {
    /// Why each row is dimmed.
    public static let dimmed = "Reconnecting to Offlane"
    /// The footer's note.
    public static let note = "Reconnecting to Offlane…"
}

extension ResultsShown {
    /// The same rows, every one dimmed (those dimmed already keep their
    /// reason), and the footer's note saying the core is away.
    public func whileAway() -> ResultsShown {
        var shown = self
        shown.sections = sections.map { section in
            ResultSection(heading: section.heading, items: section.items.map { $0.dimmed($0.dimmed ?? CoreAway.dimmed) })
        }
        var footer = footer ?? FooterShown()
        footer.said = CoreAway.note
        shown.footer = footer
        return shown
    }
}

extension FakeScenario {
    /// A fake core for a recorded reference state (`shown` in a reference
    /// shot): what was typed finds the sections, notes and aliases the
    /// reference showed, with the selected row's footer labels; a note in
    /// the footer is what running the selected row says; ⌘K's list is
    /// answered for the selected row and what was typed in the panel.
    ///
    /// With `away`, the state was recorded while the core was away: its rows
    /// are served without the dimming and note the launcher adds itself.
    public init(recorded shown: ResultsShown, name: String, away: Bool = false) {
        self.init(name: name, settings: Self.sampleSettings(), menu: Self.sampleMenu)
        var sections = shown.sections
        var said = shown.footer?.said
        if away {
            sections = sections.map { section in
                ResultSection(
                    heading: section.heading,
                    items: section.items.map { $0.dimmed == CoreAway.dimmed ? $0.dimmed(nil) : $0 })
            }
            if said == CoreAway.note { said = nil }
        }
        let rows = sections.flatMap(\.items)
        let selected = rows.indices.contains(shown.selected) ? rows[shown.selected] : nil
        var footers: [String: [FooterShown.Entry]] = [:]
        if let selected, let entries = shown.footer?.entries, !entries.isEmpty { footers[selected.id] = entries }
        searches[shown.query] = LauncherAnswers.Search(
            sections: sections, notes: shown.notes, aliases: shown.aliases, footers: footers)
        if let selected, let said {
            runs[selected.id] = [["kind": "done", "hide": false, "toast": .string(said)]]
        }
        if let selected, let panel = shown.actions {
            actions[FakeScenario.actionsKey(selected.id, panel.filter)] = LauncherAnswers.Actions(
                title: panel.title, sections: panel.sections, more: panel.more)
        }
    }
}

/// A recorded state played through a core: the launcher's half of what the
/// reference showed (what was typed, the selection, ⌘ held, the scroll, the
/// ⌘K panel's field, selection and confirm) is put back as recorded; the
/// core's half (rows, notes, aliases, footer labels, the note a run left,
/// ⌘K's list) is asked of the core.
public enum RecordedState {
    /// With `away`, the state was recorded while the core was away: the
    /// note that says so is the launcher's, not a run's.
    public static func replay(
        _ recorded: ResultsShown, through core: some CoreCaller, away: Bool = false
    ) async throws -> ResultsShown {
        let found = try await core.search(recorded.query, seq: 1)
        var shown = ResultsShown(
            query: recorded.query, sections: found.sections, selected: recorded.selected,
            numbers: recorded.numbers, aliases: found.aliases, notes: found.notes, scrollTop: recorded.scrollTop)
        let rows = shown.rows
        guard rows.indices.contains(shown.selected) else { return shown }
        let selected = rows[shown.selected]
        if recorded.footer != nil {
            var footer = FooterShown(entries: found.footers[selected.id] ?? [])
            if let said = recorded.footer?.said, !(away && said == CoreAway.note),
               case .done(let done) = try await core.run(selected.id) {
                footer.said = done.toast
            }
            shown.footer = footer
        }
        if let panel = recorded.actions {
            let list = try await core.actions(for: selected.id, filter: panel.filter)
            shown.actions = ActionsShown(
                title: list.title, filter: panel.filter, sections: list.sections, more: list.more,
                selected: panel.selected, confirming: panel.confirming, scrollTop: panel.scrollTop)
        }
        return shown
    }
}
