#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import SwiftUI

/// The first-run walkthrough in the panel: the step the core gives, and
/// what its page says of its own (a call that failed, a hotkey that
/// wasn't taken). What the steps are, say and count as done is the
/// core's; the panel draws the step and sends its buttons back.
@MainActor
@Observable
final class WalkModel {
    /// The step to show, until the walkthrough is done.
    var walkthrough: Contract.Walkthrough?
    /// Said in the page's bar (a call to the core failed).
    var note: String?
    /// Why the hotkey chosen wasn't taken.
    var problem: String?
    /// The page's hotkey field is taking the keys pressed.
    var recording = false {
        didSet { if recording != oldValue { onRecording(recording) } }
    }
    @ObservationIgnored var onNext: () -> Void = {}
    @ObservationIgnored var onSkip: () -> Void = {}
    /// Open System Settings, on the Accessibility step.
    @ObservationIgnored var onAllow: () -> Void = {}
    /// A hotkey was recorded on the hotkey step.
    @ObservationIgnored var onHotkey: (String) -> Void = { _ in }
    @ObservationIgnored var onRecording: (Bool) -> Void = { _ in }
    /// The keys go back to the search field (from the card's buttons).
    @ObservationIgnored var onToField: () -> Void = {}
}

/// A button of the walkthrough's bar (Walkthrough.tsx's barButton): a pill
/// as tall as the footer's, the menu's grey over frosted glass with a
/// line, the body's size, medium.
struct WalkBarButton: View {
    let title: String
    /// The main one: white, with ↵ in a keycap.
    var main = false
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.pillGap) {
                Text(title)
                    .launcherText(Look.Font.bodyMedium, main ? ink.ink : ink.soft)
                    .padding(.trailing, main ? Look.labelAfter : 0)
                if main { Keycaps(keys: ["↵"]) }
            }
            .padding(.leading, Look.walkBarSide)
            .padding(.trailing, main ? Look.walkBarMainTrailing : Look.walkBarSide)
            .fixedSize()
            .modifier(PillBackground(glass: true))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(PanelControl.walkthrough.identifier(main ? 1 : 0))
    }
}

/// A button of the walkthrough's card, and its page's Open System
/// Settings (cardButton): small and medium in a line, a continuous 8 pt
/// corner; the main one on the bar's grey.
struct WalkCardButton: View {
    let title: String
    var main = false
    var index = 0
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.walkCardButtonRadius, style: .continuous)
        Button(action: action) {
            Text(title)
                .launcherText(Look.Font.smallMedium, ink.ink)
                .padding(.horizontal, Look.walkCardButtonSide)
                .frame(height: Look.walkCardButton)
                .background { if main { shape.fill(ink.bar) } }
                .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityIdentifier(PanelControl.walkthrough.identifier(index))
    }
}

/// A step that is all there is to do (the hotkey, Accessibility), in
/// place of the search and its rows (Walkthrough.tsx's WalkPage): "Step 1
/// of 3" where the search field is, the step's title and what it says,
/// its own control, and at the bottom Skip, a note and the main button
/// with ↵.
struct WalkPageView: View {
    let walk: WalkModel
    let walkthrough: Contract.Walkthrough
    @Environment(\.panelInk) private var ink

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(WalkRules.stepLine(walkthrough))
                    .launcherText(Look.Font.smallMedium, ink.soft)
                    .padding(.horizontal, Look.walkSide)
                    .frame(maxWidth: .infinity, minHeight: Look.searchHeight, maxHeight: Look.searchHeight, alignment: .leading)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(walkthrough.title)
                            .launcherText(Look.Font.heading1, ink.ink)
                            .accessibilityAddTraits(.isHeader)
                        WalkText(text: walkthrough.detail)
                            .frame(maxWidth: Look.walkText, alignment: .leading)
                            .padding(.top, Look.walkDetailTop)
                        if let hotkey = walkthrough.hotkey {
                            WalkHotkeyStep(walk: walk, hotkey: hotkey)
                        }
                        if let allowed = walkthrough.accessibility {
                            accessibility(allowed)
                        }
                    }
                    .padding(.horizontal, Look.walkSide)
                    .padding(.bottom, Look.listBottom)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }
            HStack(spacing: Look.footerGap) {
                WalkBarButton(title: walkthrough.skip) { walk.onSkip() }
                Text(walk.note ?? "")
                    .launcherText(Look.Font.small, ink.soft)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.updatesFrequently)
                WalkBarButton(title: walkthrough.next, main: true) { walk.onNext() }
            }
            .padding(.horizontal, Look.footerSide)
            .padding(.bottom, Look.footerBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WalkRules.announcement(walkthrough))
    }

    /// The Accessibility step's row: "Allowed" with a tick, or the button
    /// that opens System Settings.
    @ViewBuilder
    private func accessibility(_ state: Contract.PermissionRowState) -> some View {
        HStack(spacing: Look.walkAllowedGap) {
            if state == .granted {
                LineIcon(name: "Check", size: Look.walkCheck, color: ink.token("done"))
                    .accessibilityHidden(true)
                Text(WalkRules.allowed).launcherText(Look.Font.bodyMedium, ink.ink)
            } else {
                WalkCardButton(title: WalkRules.openSettings, main: true, index: 2) { walk.onAllow() }
            }
        }
        .frame(height: Look.field)
        .padding(.top, Look.walkRowTop)
    }
}

/// A step's running text (text-launcher-body leading-relaxed, soft): its
/// lines as far apart as the CSS's, which are taller than the font's own,
/// half of the extra above the first and under the last.
struct WalkText: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        let font = Look.Font.page
        let extra = max(0, font.extraLeading(natural: PanelText.lineHeight(font.nsFont)))
        Text(text)
            .font(font.font)
            .foregroundStyle(ink.soft)
            .lineSpacing(extra)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, extra / 2)
    }
}

/// The hotkey step's own part: the hotkey in a field that records another
/// when clicked, a note under it (or why the one chosen wasn't taken),
/// then how to free the hotkey that is wanted, as numbered steps.
struct WalkHotkeyStep: View {
    let walk: WalkModel
    let hotkey: Contract.WalkthroughHotkey
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Look.walkRowGap) {
                Text(WalkRules.hotkeyLabel).launcherText(Look.Font.smallMedium, ink.soft)
                HotkeyRecorder(
                    value: hotkey.shown, label: WalkRules.hotkeyLabel,
                    identifier: PanelControl.walkthrough.identifier(3),
                    onChange: { walk.onHotkey($0) }, onRecording: { walk.recording = $0 })
                    .frame(width: Look.walkHotkey, height: Look.field)
                    .modifier(FieldBezel(wrong: walk.problem != nil, focused: walk.recording))
            }
            .padding(.top, Look.walkRowTop)
            Text(walk.problem ?? (walk.recording ? WalkRules.recordingNote : WalkRules.recordNote))
                .font(Look.Font.note.font)
                .foregroundStyle(walk.problem != nil ? ink.error : ink.soft)
                .fixedSize(horizontal: false, vertical: true)
                .cssLines(Look.Font.note)
                .padding(.top, Look.walkNoteTop)
            Text(hotkey.freeing.title)
                .launcherText(Look.Font.heading2, ink.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Look.walkRowTop)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(hotkey.freeing.steps.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .top, spacing: 0) {
                        // list-decimal pl-5: the number ends where the
                        // line starts, a space before it.
                        WalkText(text: "\(index + 1). ")
                            .frame(width: Look.walkListIndent, alignment: .trailing)
                        WalkText(text: line)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: Look.walkText, alignment: .leading)
            .padding(.top, Look.walkDetailTop)
        }
    }
}

/// The step that is tried in the launcher itself, as a card over the rows
/// (Walkthrough.tsx's WalkCard): its title and "Step 3 of 3 · …", Skip and
/// the main button, then each thing to try with a tick once it is done.
struct WalkCardView: View {
    let walk: WalkModel
    let walkthrough: Contract.Walkthrough
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.walkCardRadius, style: .continuous)
        let tries = walkthrough.tries ?? []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Look.walkCardGap) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(walkthrough.title)
                        .launcherText(Look.Font.bodyMedium, ink.ink)
                        .truncationMode(.tail)
                        .accessibilityAddTraits(.isHeader)
                    Text(WalkRules.cardLine(walkthrough))
                        .launcherText(Look.Font.small, ink.soft)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Look.walkCardButtonGap) {
                    WalkCardButton(title: walkthrough.skip, index: 0) { walk.onSkip() }
                    WalkCardButton(title: walkthrough.next, main: true, index: 1) { walk.onNext() }
                }
            }
            if !tries.isEmpty {
                VStack(alignment: .leading, spacing: Look.walkTriesGap) {
                    ForEach(Array(tries.enumerated()), id: \.offset) { _, row in
                        WalkTryRow(row: row)
                    }
                }
                .padding(.top, Look.walkTriesTop)
            }
        }
        .padding(.horizontal, Look.walkCardPadSide)
        .padding(.vertical, Look.walkCardPadTop)
        .background(shape.fill(ink.active))
        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
        .padding(.horizontal, Look.walkCardSide)
        .padding(.bottom, Look.walkCardBottom)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(walkthrough.title)
    }
}

/// One of the things to try: a tick once done (its title soft then), a
/// ring until then, its title and what to do.
struct WalkTryRow: View {
    let row: Contract.WalkTryRow
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: Look.walkTryGap) {
            if row.done {
                LineIcon(name: "Check", size: Look.walkCheck, color: ink.token("done"))
            } else {
                // The pill's corner on a box this small, continuous: a
                // squircle.
                RoundedRectangle(cornerRadius: min(Look.walkTickRadius, Look.walkTick / 2), style: .continuous)
                    .strokeBorder(ink.line, lineWidth: Look.line)
                    .frame(width: Look.walkTick, height: Look.walkTick)
                    .padding(Look.line)
            }
            Text(row.title)
                .launcherText(Look.Font.smallMedium, row.done ? ink.soft : ink.ink)
                .fixedSize()
            Text(row.detail)
                .launcherText(Look.Font.small, ink.soft)
                .truncationMode(.tail)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.done ? "Done:" : "To do:") \(row.title)")
        .accessibilityValue(row.detail)
    }
}
#endif
