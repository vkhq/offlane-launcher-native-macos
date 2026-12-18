#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The runs started from the panel, under the search field, as
/// JobCards.tsx draws them: one card each (as the walkthrough's card), its
/// picture of how it stands, its title and line, its buttons (the first
/// being what ↵ does, on the bar's grey), and under one running how far it
/// is. Past 176 pt they scroll. The keys stay in the field: the button
/// they are on (`focus`), only as the person moved them there, is drawn as
/// the Electron launcher's focused one, with its ring.
struct JobCardsView: View {
    let jobs: [Contract.QuickJob]
    let focus: JobCards.Focus?
    let onAction: (String, Contract.QuickJobAction) -> Void

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical) {
                VStack(spacing: Look.jobsGap) {
                    ForEach(Array(jobs.enumerated()), id: \.element.id) { index, job in
                        JobCardView(
                            job: job, index: index, focused: focus?.job == job.id ? focus?.button : nil,
                            onAction: { onAction(job.id, $0) })
                    }
                }
                .padding(.horizontal, Look.jobsSide)
                .padding(.bottom, Look.jobsBottom)
            }
            // The card with the keys is kept in sight; as the keys leave
            // the stack it goes back to its top, where the newest card is,
            // not left wherever ↓ took them.
            .onChange(of: focus) { _, now in
                if let job = now?.job { scroller.scrollTo(job) } else { toTop(scroller) }
            }
            // A new card brings it back to its top too, unless the keys are
            // in it: the button with them stays in sight.
            .onChange(of: jobs.map(\.id)) { before, now in
                if JobCards.stackToTop(before: Set(before), now: now, keysIn: focus != nil) { toTop(scroller) }
            }
        }
        .scrollIndicators(.never)
        .frame(maxHeight: Look.jobsMax)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Jobs")
    }
}

extension JobCardsView {
    private func toTop(_ scroller: ScrollViewProxy) {
        if let first = jobs.first?.id { scroller.scrollTo(first, anchor: .top) }
    }
}

/// One run's card.
struct JobCardView: View {
    let job: Contract.QuickJob
    let index: Int
    /// The button the keys are on, if they are on this card.
    let focused: Int?
    let onAction: (Contract.QuickJobAction) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.walkCardRadius, style: .continuous)
        let actions = JobCards.actions(job)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Look.walkCardGap) {
                JobStateIcon(state: job.state)
                VStack(alignment: .leading, spacing: 0) {
                    title
                    Text(job.detail)
                        .launcherText(Look.Font.small, job.state == .failed ? ink.errorSoft : ink.soft)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(job.detail)
                HStack(spacing: Look.walkCardButtonGap) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { at, action in
                        JobCardButton(
                            title: JobCards.title(action), main: at == 0, focused: focused == at,
                            identifier: PanelControl.jobCard.identifier(index) + ".\(at)"
                        ) { onAction(action) }
                    }
                }
            }
            if job.state == .running {
                JobProgress(progress: job.progress, label: job.title)
                    .padding(.top, Look.jobProgressTop)
            }
        }
        // Its 1 pt border is outside its padding, as the CSS box has it.
        .padding(.horizontal, Look.walkCardPadSide + Look.line)
        .padding(.vertical, Look.walkCardPadTop + Look.line)
        .background(shape.fill(ink.active))
        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(job.title)
        .accessibilityIdentifier(PanelControl.jobCard.identifier(index))
    }

    /// Its title; a button that opens its run in History when it is there.
    @ViewBuilder private var title: some View {
        let text = Text(job.title).launcherText(Look.Font.bodyMedium, ink.ink).truncationMode(.tail)
        if job.opens == true {
            Button { onAction(.session) } label: { text }
                .buttonStyle(.plain)
                .accessibilityLabel("\(job.title): \(JobCards.title(.session))")
        } else {
            text
        }
    }
}

/// How a run stands: a turning ring while it runs (still with Reduce
/// Motion), a tick once done, a warning if it failed; 18 pt.
struct JobStateIcon: View {
    let state: Contract.PillViewState
    @Environment(\.panelInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turned = false

    var body: some View {
        switch state {
        case .running:
            LineIcon(name: "LoaderCircle", size: Look.jobIcon, color: ink.token("soft"))
                // A whole turn: its first and last look the same.
                .rotationEffect(.degrees(turned ? 360 : 0))
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { turned = true }
                }
                .accessibilityHidden(true)
        case .done:
            LineIcon(name: "Check", size: Look.jobIcon, color: ink.token("done")).accessibilityHidden(true)
        default:
            LineIcon(name: "CircleAlert", size: Look.jobIcon, color: ink.token("error")).accessibilityHidden(true)
        }
    }
}

/// A card's button (the walkthrough card's): the main one on the bar's
/// grey; with the keys on it, its border strong and its ground the line's
/// (focus-visible); the pointer over it, the line's ground.
struct JobCardButton: View {
    let title: String
    let main: Bool
    let focused: Bool
    let identifier: String
    let action: () -> Void
    @State private var over = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.walkCardButtonRadius, style: .continuous)
        Button(action: action) {
            Text(title)
                .launcherText(Look.Font.smallMedium, ink.ink)
                .padding(.horizontal, Look.walkCardButtonSide)
                .frame(height: Look.walkCardButton)
                .background {
                    if focused || over { shape.fill(ink.line) } else if main { shape.fill(ink.bar) }
                }
                .overlay(shape.strokeBorder(focused ? ink.token("focusStrong").color : ink.line, lineWidth: Look.line))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { over = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// How far a run is: a thin bar on the line's grey, filled in white to
/// its percent, or a short part of it, fading in and out, while it can't
/// tell.
struct JobProgress: View {
    let progress: Double?
    let label: String
    @Environment(\.panelInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var faded = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.jobProgressRadius, style: .continuous)
        let part = min(100, max(0, progress ?? Look.jobProgressUnknown)) / 100
        GeometryReader { box in
            Rectangle()
                .fill(ink.ink)
                .frame(width: box.size.width * part)
                .opacity(progress == nil && faded ? 0.5 : 1)
        }
        .frame(height: Look.jobProgress)
        .background(ink.line)
        .clipShape(shape)
        .onAppear {
            guard progress == nil, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { faded = true }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(progress.map { "\(Int($0.rounded()))%" } ?? "")
        .accessibilityAddTraits(.updatesFrequently)
    }
}
#endif
