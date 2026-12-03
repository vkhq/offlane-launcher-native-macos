#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The bar at the bottom of the panel, on its material under a hairline:
/// what an action did at the left, in secondary text, and at the right
/// what ↵, ⌘↵ and ⌘K do with the selected row, each a borderless button
/// with its keys after it as a menu shows a key equivalent. Clicking one
/// does what its keys do; VoiceOver has each as a button with its keys,
/// and with full keyboard access ⇥ reaches them.
struct FooterView: View {
    let footer: FooterShown
    var onEntry: (FooterShown.Entry) -> Void = { _ in }

    var body: some View {
        HStack(spacing: Tokens.Spacing.s4) {
            if let said = footer.said {
                Text(said)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Spacer(minLength: 0)
            ForEach(Array(footer.entries.enumerated()), id: \.offset) { index, entry in
                if index > 0 {
                    Divider().frame(height: Tokens.Spacing.s4)
                }
                FooterEntry(entry: entry, first: index == 0, last: index == footer.entries.count - 1) {
                    onEntry(entry)
                }
            }
        }
        .padding(.horizontal, Tokens.Spacing.s4)
        .frame(width: Tokens.Panel.width, height: PanelLayout.bar)
    }
}

/// One of the bar's actions: its label (the first, what ↵ does, at most
/// 240 pt; later ones at most 176 pt, but the last whole) and its keys in
/// secondary text, as a borderless button.
struct FooterEntry: View {
    let entry: FooterShown.Entry
    let first: Bool
    let last: Bool
    let action: () -> Void

    var body: some View {
        let limit: CGFloat = first ? Tokens.Spacing.s60 : (last ? .infinity : Tokens.Spacing.s44)
        Button(action: action) {
            HStack(spacing: Tokens.Spacing.s1_5) {
                Text(entry.label)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: limit, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                Text(entry.shortcut)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .font(.callout)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        // With full keyboard access, ⇥ from the field reaches it.
        .help("\(entry.label) (\(entry.shortcut))")
        .accessibilityLabel(entry.label)
        .accessibilityValue(entry.shortcut)
        .layoutPriority(first ? 1 : 0)
    }
}
#endif
