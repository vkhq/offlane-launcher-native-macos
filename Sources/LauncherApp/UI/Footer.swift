#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The footer, floating over the list's bottom as the design has it: at
/// the left the filter's round pill when the view has a filter, then what
/// an action did; at the right the action pill, with what ↵ does (and ⌘↵)
/// and Actions, each label with its keys in keycaps. Each is a button that
/// does what its keys do; VoiceOver has each with its keys, and with full
/// keyboard access ⇥ reaches them.
struct FooterView: View {
    let footer: FooterShown
    var onEntry: (FooterShown.Entry) -> Void = { _ in }
    /// The view's filter, as a pill with its menu; nil, none.
    var filter: FilterPill.Model?
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: Design.Size.searchGap) {
            if let filter {
                FilterPill(model: filter)
            }
            if let said = footer.said {
                Text(said)
                    .designText(Design.Font.action, ink.secondary)
                    .truncationMode(.tail)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Spacer(minLength: 0)
            if !footer.entries.isEmpty {
                ActionPill(entries: footer.entries, onEntry: onEntry)
            }
        }
        .padding(.leading, Design.Size.footerLeading)
        .padding(.trailing, Design.Size.footerTrailing)
        .frame(maxWidth: .infinity)
        .frame(height: Design.Size.footerHeight)
    }
}

/// The action pill: the first entry (what ↵ does) in the title's colour
/// and weight, the others as "Actions" is, each followed by its keycaps.
struct ActionPill: View {
    let entries: [FooterShown.Entry]
    let onEntry: (FooterShown.Entry) -> Void

    var body: some View {
        HStack(spacing: Design.Size.actionBarGap) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                FooterEntry(entry: entry, first: index == 0) { onEntry(entry) }
            }
        }
        .padding(.leading, Design.Size.actionBarLeading)
        .padding(.trailing, Design.Size.actionBarTrailing)
        // As wide as its actions, no wider.
        .fixedSize(horizontal: true, vertical: false)
        .modifier(PillBackground())
    }
}

/// One of the pill's actions: its label (the first at most 240 pt) and its
/// keycaps, as a plain button.
struct FooterEntry: View {
    let entry: FooterShown.Entry
    let first: Bool
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            HStack(spacing: first ? Design.Size.primaryGap : Design.Size.actionsGap) {
                Text(entry.label)
                    .designText(first ? Design.Font.primaryAction : Design.Font.action, first ? ink.title : Design.Color.action.color)
                    .truncationMode(.tail)
                    .frame(maxWidth: first ? Tokens.Spacing.s60 : nil, alignment: .leading)
                Keycaps(keys: entry.keys)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // With full keyboard access, ⇥ from the field reaches it.
        .help("\(entry.label) (\(entry.shortcut))")
        .accessibilityLabel(entry.label)
        .accessibilityValue(entry.shortcut)
        .layoutPriority(first ? 0 : 1)
    }
}

/// The filter's round pill: the design's two-line icon, and the view's
/// choices in a menu, the chosen one ticked.
struct FilterPill: View {
    struct Model {
        let label: String
        let options: [(value: String, label: String)]
        let chosen: String
        let choose: (String) -> Void
    }

    let model: Model

    var body: some View {
        Menu {
            Picker(model.label, selection: Binding(get: { model.chosen }, set: { model.choose($0) })) {
                ForEach(model.options, id: \.value) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.inline)
        } label: {
            // A menu's label draws text and images only: the glyph as one.
            Image(nsImage: FilterGlyph.image)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: Design.Size.pillHeight)
        .modifier(PillBackground())
        .help(model.label)
        .accessibilityLabel(model.label)
        .accessibilityValue(model.options.first { $0.value == model.chosen }?.label ?? "")
    }
}

/// Two lines, the lower shorter: the design's filter icon, stroked at
/// 1.33 pt on its 16 pt box.
@MainActor
enum FilterGlyph {
    static let image: NSImage = {
        let side = Design.Size.filterIcon
        let image = NSImage(size: CGSize(width: side, height: side), flipped: true) { rect in
            let w = rect.width, h = rect.height
            let path = NSBezierPath()
            path.move(to: CGPoint(x: w * 0.125, y: h * 0.34))
            path.line(to: CGPoint(x: w * 0.875, y: h * 0.34))
            path.move(to: CGPoint(x: w * 0.28, y: h * 0.66))
            path.line(to: CGPoint(x: w * 0.72, y: h * 0.66))
            path.lineWidth = Design.Size.filterIconStroke
            path.lineCapStyle = .round
            Design.Color.pillIcon.nsColor.setStroke()
            path.stroke()
            return true
        }
        image.accessibilityDescription = nil
        return image
    }()
}
#endif
