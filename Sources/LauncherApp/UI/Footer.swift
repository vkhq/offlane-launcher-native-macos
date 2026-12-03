#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The bar over the end of the list: what an action did, said at the
/// left, and at the right what ↵ and ⌘↵ do with the selected item and the
/// ⌘K panel, each with its keys. System text; the pills become a plain bar
/// later in the rework.
struct FooterView: View {
    let footer: FooterShown

    /// From the bar's top to the panel's bottom.
    static let height = Tokens.Spacing.s9 + Tokens.Spacing.s2

    var body: some View {
        HStack(spacing: Tokens.Spacing.s3) {
            if let said = footer.said {
                Text(said)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, Tokens.Spacing.s3_5)
                    .frame(height: Tokens.Spacing.s9)
                    .background(FooterPill())
            }
            Spacer(minLength: 0)
            if !footer.entries.isEmpty {
                HStack(spacing: Tokens.Spacing.s1) {
                    ForEach(Array(footer.entries.enumerated()), id: \.offset) { index, entry in
                        FooterEntry(entry: entry, first: index == 0, last: index == footer.entries.count - 1)
                    }
                }
                .padding(.leading, Tokens.Spacing.s3_5)
                .padding(.trailing, Tokens.Spacing.s2_5)
                .frame(height: Tokens.Spacing.s9)
                .background(FooterPill())
                .fixedSize()
                .layoutPriority(1)
            }
        }
        .padding(.horizontal, Tokens.Spacing.s2)
        .padding(.bottom, Tokens.Spacing.s2)
        .frame(width: Tokens.Panel.width, height: Self.height, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([footer.said] + footer.entries.map { "\($0.label) \($0.keys.joined())" }).compactMap { $0 }
                .joined(separator: ", ")
        )
    }
}

/// A footer pill's capsule: the control background with a hairline round
/// it, opaque over the rows under it.
struct FooterPill: View {
    var body: some View {
        Capsule(style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: Tokens.BorderWidth.px1)
            )
    }
}

/// One of the footer's labels and its keys: the first label primary (at
/// most 240 pt), later ones secondary (at most 176 pt, but the last whole).
struct FooterEntry: View {
    let entry: FooterShown.Entry
    let first: Bool
    let last: Bool

    var body: some View {
        let limit: CGFloat = first ? Tokens.Spacing.s60 : (last ? .infinity : Tokens.Spacing.s44)
        Text(entry.label)
            .font(.callout.weight(.medium))
            .foregroundStyle(first ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
            .lineLimit(1)
            .frame(maxWidth: limit, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, first ? 0 : Tokens.Spacing.s3 - Tokens.Spacing.s1)
            .padding(.trailing, Tokens.Spacing.s1)
        ForEach(Array(entry.keys.enumerated()), id: \.offset) { _, key in
            Keycap(key: key)
        }
    }
}

/// A key's cap: the key in Subheadline (11 pt), secondary, in a rounded
/// outline.
struct Keycap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(minWidth: Tokens.Spacing.s4_5, minHeight: Tokens.Spacing.s4_5)
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.Radius.px5, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: Tokens.BorderWidth.px1)
            )
    }
}
#endif
