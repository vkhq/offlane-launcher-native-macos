import Foundation

extension Item {
    /// The same row, dimmed for `reason` (or not dimmed, for nil).
    public func dimmed(_ reason: String?) -> Item {
        Item(
            id: id, source: source, title: title, subtitle: subtitle, symbol: symbol, kind: kind, confirm: confirm,
            clip: clip, alias: alias, detail: detail, folder: folder, does: does, dimmed: reason, icon: icon,
            calc: calc, actions: actions)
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
        searches[shown.query] = SearchAnswer(
            sections: sections, notes: shown.notes, aliases: shown.aliases, footers: footers,
            access: shown.access)
        if let selected, let said {
            runs[selected.id] = [(try? JSONValue(encoding: Contract.RunAnswer.done(hide: false, toast: said))) ?? .null]
        }
        if let selected, let panel = shown.actions {
            actions[selected.id] = Self.descriptors(panel.sections)
        }
    }

    /// ⌘K's sections as the core's descriptors: each section a group whose
    /// heading is that section's.
    static func descriptors(_ sections: [ActionsShown.Section]) -> [Contract.ActionDescriptor] {
        var last = ""
        return sections.flatMap { section -> [Contract.ActionDescriptor] in
            let named = ActionsShown.groupHeadings.first { $0.value == section.heading && !$0.value.isEmpty }?.key
            // Two sections in a row without a heading: the main group, then the danger one.
            let group = named ?? (last == "main" ? "danger" : "main")
            last = group
            return section.actions.map {
                Contract.ActionDescriptor(
                    id: Contract.ActionId(rawValue: $0.id), title: $0.title, group: Contract.ActionGroup(rawValue: group),
                    shortcut: $0.shortcut, destructive: $0.destructive, toolId: $0.toolId, choice: $0.choice,
                    index: $0.index,
                    submenu: $0.submenu.map { inside in
                        inside.map {
                            Contract.SubAction(
                                id: Contract.ActionId(rawValue: $0.id), title: $0.title,
                                group: Contract.ActionGroup(rawValue: group), index: $0.index, choice: $0.choice,
                                toolId: $0.toolId, shortcut: $0.shortcut, destructive: $0.destructive)
                        }
                    })
            }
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
            numbers: recorded.numbers, aliases: found.aliases, notes: found.notes, scrollTop: recorded.scrollTop,
            access: found.access, accessFocus: recorded.accessFocus)
        let rows = shown.rows
        guard rows.indices.contains(shown.selected) else { return shown }
        let selected = rows[shown.selected]
        if recorded.footer != nil {
            var footer = FooterShown(entries: found.footers[selected.id] ?? [])
            if let said = recorded.footer?.said, !(away && said == CoreAway.note),
               let action = selected.actions.first,
               case .done(let done) = try await core.run(selected.id, action: action, query: recorded.query).value {
                footer.said = done.toast
            }
            shown.footer = footer
        }
        if let panel = recorded.actions {
            var list = try await core.actions(for: selected)
            list.filter = panel.filter
            list.selected = panel.selected
            list.confirming = panel.confirming
            list.scrollTop = panel.scrollTop
            shown.actions = list
        }
        return shown
    }
}
