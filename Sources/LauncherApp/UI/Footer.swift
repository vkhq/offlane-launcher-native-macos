#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The bar over the end of a list, as Footer.tsx draws it: what an action
/// did at the left, in a pill of its own; at the right one pill with what
/// ↵ does (and ⌘↵) and Actions, each label followed by its keys. Each
/// label and its keys is a button that does what its keys do; VoiceOver has
/// each with its keys, and with full keyboard access ⇥ reaches them.
struct FooterView: View {
    let footer: FooterShown
    var onEntry: (FooterShown.Entry) -> Void = { _ in }
    /// The form's bar: its pills over frosted glass, in the body size.
    var form = false

    var body: some View {
        HStack(spacing: Look.footerGap) {
            if let said = footer.said {
                SaidPill(text: said, form: form)
            } else if let details = footer.details {
                // Runs under way: not read out at each step.
                SaidPill(text: details, form: form, quiet: true)
            }
            Spacer(minLength: 0)
            if !footer.entries.isEmpty {
                ActionPill(entries: footer.entries, form: form, onEntry: onEntry)
            }
        }
        .padding(.horizontal, Look.footerSide)
        .padding(.bottom, Look.footerBottom)
        .frame(maxWidth: .infinity)
    }
}

/// What is said at the left (Footer.tsx's Said): on the bar's own ground,
/// so the rows under it don't show through.
struct SaidPill: View {
    let text: String
    var form = false
    var quiet = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(text)
            .launcherText(form ? Look.Font.bodyMedium : Look.Font.small, ink.soft)
            .truncationMode(.tail)
            .padding(.horizontal, Look.saidSide)
            .modifier(PillBackground(glass: form))
            .accessibilityAddTraits(quiet ? [] : .updatesFrequently)
    }
}

/// The action pill: the first label (what ↵ does) in white, the others
/// soft, each with its keys.
struct ActionPill: View {
    let entries: [FooterShown.Entry]
    var form = false
    let onEntry: (FooterShown.Entry) -> Void
    @Environment(\.panelInk) private var ink

    /// Entry views kept at least, the ones past the footer's entries as
    /// spares: a footer with more entries than the one before (a command's
    /// two after the suggestions, an app's three for the first letter)
    /// brings views up to date rather than making them.
    static let kept = 3

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<max(entries.count, Self.kept), id: \.self) { index in
                let spare = index >= entries.count
                let entry = spare ? Self.blank : entries[index]
                FooterEntry(entry: entry, index: index, form: form, spare: spare) { onEntry(entry) }
            }
        }
        .padding(.leading, Look.pillLeading)
        .padding(.trailing, Look.pillTrailing)
        // As wide as its actions, no wider.
        .fixedSize(horizontal: true, vertical: false)
        .modifier(PillBackground(glass: form))
    }
}

extension ActionPill {
    /// A spare entry: two keycaps, as most entries have (⌘K, ⌘↵), so the
    /// entry it becomes brings its keycaps up to date rather than making
    /// them. Not drawn, so its keys are never seen.
    static let blank = FooterShown.Entry(label: "", keys: ["⌘", "K"])
}

/// One of the pill's actions: its label (mr-1; after the first, ml-3 and
/// soft; the first at most 240 pt, a second 176) and its keys, as a plain
/// button.
struct FooterEntry: View {
    let entry: FooterShown.Entry
    let index: Int
    var form = false
    /// Kept for an entry to come (`ActionPill.kept`): no room, nothing
    /// drawn, not reached by keys or VoiceOver.
    var spare = false
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var first: Bool { index == 0 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.pillGap) {
                Text(entry.label)
                    .launcherText(form ? Look.Font.bodyMedium : Look.Font.smallMedium, first ? ink.ink : ink.soft)
                    .truncationMode(.tail)
                    .frame(maxWidth: index == 0 ? Look.firstLabelWidth : index == 1 ? Look.secondLabelWidth : nil, alignment: .leading)
                    .padding(.trailing, Look.labelAfter)
                Keycaps(keys: entry.keycaps)
            }
            .padding(.leading, first ? 0 : Look.labelBefore + Look.pillGap)
            .frame(height: Look.barHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // No tooltip, as the Electron launcher's footer has none: the keys
        // are on the pill already, and a tooltip's region set again for
        // each new footer cost its frame about 3 ms.
        // Its keys in words ("Command K"): VoiceOver doesn't read ⌘.
        .accessibilityLabel(entry.label)
        .accessibilityValue(entry.spoken)
        .accessibilityIdentifier(PanelControl.action.identifier(index))
        .modifier(SpareEntry(spare: spare))
        .layoutPriority(first ? 0 : 1)
    }
}

/// A spare entry of the bar's, kept for a footer to come: no room,
/// nothing drawn, no clicks (its content spills past its zero width),
/// not reached by keys, not said by VoiceOver.
struct SpareEntry: ViewModifier {
    let spare: Bool

    func body(content: Content) -> some View {
        content
            .frame(width: spare ? 0 : nil, alignment: .leading)
            .opacity(spare ? 0 : 1)
            .allowsHitTesting(!spare)
            .disabled(spare)
            .accessibilityHidden(spare)
    }
}

/// A form's bar (FormView.tsx): its title (or what was said) at the left,
/// its send button with ⌘↵ at the right, both over frosted glass.
struct FormBar: View {
    let views: ViewsModel
    let open: OpenView
    var note: String?

    var body: some View {
        let entries = open.footer(note: nil).entries
        FooterView(footer: FooterShown(said: note ?? Self.label(open), entries: entries), onEntry: { views.entry($0) }, form: true)
    }

    /// The form's title, unless it says it has none.
    static func label(_ open: OpenView) -> String? {
        guard case .form(let form) = open.view, form.untitled != true else { return nil }
        return form.title
    }
}
#endif
