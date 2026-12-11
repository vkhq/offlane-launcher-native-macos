#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The view shown in place of the files view until the person says whether
/// Offlane may list their files (FileAccess.tsx), as the core describes it:
/// its title, its body, its buttons with their keys, and the line under
/// them, which says so while Full Disk Access is waited for. Each button is
/// sent back to the core; ↵ and Esc press the buttons that show them, and
/// ⇥ reaches the buttons from the field (`FileAccessRules`).
struct FileAccessView: View {
    let view: Contract.FileAccessView
    /// The button the keys are on (nil: the search field).
    let focus: Int?
    let onChoose: (Contract.FileAccessParamsChoice) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(view.title)
                .launcherText(Look.Font.heading1, ink.ink)
                .accessibilityAddTraits(.isHeader)
            WalkText(text: view.body)
                .frame(maxWidth: Look.walkText, alignment: .leading)
                .padding(.top, Look.accessBodyTop)
            HStack(spacing: Look.accessButtonGap) {
                ForEach(Array(view.buttons.enumerated()), id: \.offset) { index, button in
                    FileAccessButton(
                        button: button, focused: focus == index,
                        identifier: PanelControl.fileAccess.identifier(index)
                    ) { onChoose(button.choice) }
                }
            }
            .padding(.top, Look.accessButtonsTop)
            // Said to VoiceOver as it changes: waiting for access, or not.
            Text(view.note)
                .launcherText(Look.Font.small, ink.soft)
                .padding(.top, Look.accessNoteTop)
                .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(.horizontal, Look.accessSide)
        .padding(.top, Look.accessTop)
        .padding(.bottom, Look.accessBottom)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // Its title names it; its body, then its buttons in order.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(view.title)
    }
}

/// One of the view's buttons, as a card's buttons are drawn: its label,
/// then its keys in keycaps wide enough for a word; with the keys on it,
/// its ground the line's and its border strong (focus-visible); the
/// pointer over it, the line's ground.
struct FileAccessButton: View {
    let button: Contract.FileAccessButton
    let focused: Bool
    let identifier: String
    let action: () -> Void
    @State private var over = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.accessButtonRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: Look.accessButtonGap) {
                Text(button.label).launcherText(Look.Font.smallMedium, ink.ink)
                ForEach(Array(FileAccessRules.keycaps(button).enumerated()), id: \.offset) { _, key in
                    FileAccessKey(glyph: key)
                }
            }
            .padding(.horizontal, Look.accessButtonSide)
            .frame(height: Look.accessButton)
            .background { if focused || over { shape.fill(ink.line) } }
            .overlay(shape.strokeBorder(focused ? ink.token("focusStrong").color : ink.line, lineWidth: Look.line))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { over = $0 }
        .accessibilityLabel(button.label)
        .accessibilityHint(FileAccessRules.spoken(button) == button.label ? "" : "Shortcut: \(keysSpoken)")
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private var keysSpoken: String {
        (button.keys ?? []).map { KeyGlyphs.spoken([$0]) }.joined(separator: ", ")
    }
}

/// A key a button says (FileAccess.tsx's keyHint): 18 pt tall, at least as
/// wide, 4 pt in at its sides, a continuous 5 pt corner and a 1 pt line,
/// the key in the caption size, soft.
struct FileAccessKey: View {
    let glyph: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(glyph)
            .font(Look.Font.key.font)
            .foregroundStyle(ink.soft)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Look.accessKeySide)
            .frame(minWidth: Look.keycap, minHeight: Look.keycap, maxHeight: Look.keycap)
            .overlay(
                RoundedRectangle(cornerRadius: Look.keycapRadius, style: .continuous)
                    .strokeBorder(ink.line, lineWidth: Look.line)
            )
            .accessibilityHidden(true)
    }
}
#endif
