#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// Everything drawn in the panel, as the Electron launcher lays it out
/// (LauncherApp.tsx): the search row at the top, the list under it to the
/// bottom, its end faded out, and over it the footer's pills; the dark tint
/// over the material, clipped to the panel's continuous corner. Dark
/// whatever the appearance; Increase Contrast applies on top (`PanelInk`).
struct PanelView: View {
    let field: KeyField
    let state: PanelState
    let results: ResultsModel
    /// The views the core opened over the search.
    var views = ViewsModel()
    var onUnpin: () -> Void = {}
    /// One of the bar's actions was clicked.
    var onFooterEntry: (FooterShown.Entry) -> Void = { _ in }

    var body: some View {
        PanelBody(
            field: field, state: state, results: results, views: views, onUnpin: onUnpin, onFooterEntry: onFooterEntry)
            .panelLook()
            // The window's title bar is hidden: the content fills it all.
            .ignoresSafeArea()
            // The selection is shown while the panel has the keys.
            .environment(\.panelIsKey, state.isKey)
    }
}

/// The panel's parts, with its colours from the environment.
struct PanelBody: View {
    let field: KeyField
    let state: PanelState
    let results: ResultsModel
    let views: ViewsModel
    let onUnpin: () -> Void
    let onFooterEntry: (FooterShown.Entry) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous)
        let open = state.notice == nil ? views.top : nil
        // The walkthrough's step: a page in place of everything, or a card
        // over the rows (walkPlace).
        let walk = state.notice == nil ? state.walk.walkthrough : nil
        let place = WalkRules.place(step: walk?.step.rawValue, view: open != nil, held: state.held != nil)
        // Slim Start: neither list nor bar, only the field.
        let slim = state.slim && state.notice == nil && open == nil
        ZStack(alignment: .bottom) {
            if place == .page, let walk {
                WalkPageView(walk: state.walk, walkthrough: walk)
            } else {
                rows(open: open, card: place == .card ? walk : nil, slim: slim)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .background(shape.fill(ink.tint))
        .clipShape(shape)
    }

    /// The search row, what is under it and the bar over that.
    @ViewBuilder
    private func rows(open: OpenView?, card: Contract.Walkthrough?, slim: Bool) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                SearchRow(
                    field: field, state: state, view: open, views: views, onUnpin: onUnpin, onBack: { views.onBack() },
                    onPreviewHeld: { state.onPreviewHeld() }, onReleaseHeld: { state.onReleaseHeld() })
                if !state.jobs.isEmpty, state.notice == nil {
                    JobCardsView(
                        jobs: state.jobs, focus: state.cardFocus, onAction: { state.onJobAction($0, $1) })
                }
                if let card {
                    WalkCardView(walk: state.walk, walkthrough: card)
                }
                if slim {
                    Spacer(minLength: 0)
                } else if let notice = state.notice {
                    AwayNoticeView(notice: notice, onOpen: state.onOpenOfflane)
                } else if let open {
                    ViewBody(views: views, open: open, isKey: state.isKey)
                        .frame(maxHeight: .infinity)
                } else if let access = results.access {
                    // The files view, until the person says whether Offlane
                    // may list their files: the view that asks, in place of
                    // the rows (there are none meanwhile).
                    VStack(spacing: 0) {
                        FileAccessView(
                            view: access, focus: results.accessFocus, onChoose: { state.onAccessChoice($0) })
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ResultList(model: results, isKey: state.isKey)
                        .frame(maxHeight: .infinity)
                }
            }
            // VoiceOver reads the field and the rows, then the bar over them.
            .accessibilitySortPriority(1)
            if state.notice == nil, !slim {
                PanelBar(results: results, views: views, open: open, onFooterEntry: onFooterEntry)
                    // A box of its own size whatever it holds: a new footer
                    // (longer labels, another key) is laid out within it,
                    // and the field and the rows beside it aren't laid out
                    // again for it.
                    .frame(width: Look.panelWidth, height: Look.barHeight + Look.footerBottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The bar over the rows: the selected row's actions, a view's or a
/// form's. It reads the model's footer itself, so a new one (the first
/// letter's rows after the suggestions') brings only the bar up to date,
/// not the panel's body around it; in its fixed box, nor the panel's
/// layout.
struct PanelBar: View {
    let results: ResultsModel
    let views: ViewsModel
    let open: OpenView?
    let onFooterEntry: (FooterShown.Entry) -> Void

    var body: some View {
        if let open {
            if case .form = open.view {
                FormBar(views: views, open: open, note: results.footer?.said)
            } else {
                FooterView(footer: open.footer(note: results.footer?.said), onEntry: { views.entry($0) })
            }
        } else {
            FooterView(footer: results.footer ?? FooterShown(), onEntry: onFooterEntry)
        }
    }
}

/// The list's end faded out (mask-b-from-85%): opaque down to 85% of its
/// height, clear at its bottom, so the rows under the footer fade away.
struct BottomFade: ViewModifier {
    func body(content: Content) -> some View {
        content.mask(
            LinearGradient(
                stops: [
                    Gradient.Stop(color: .black, location: 0),
                    Gradient.Stop(color: .black, location: Look.fadeFrom),
                    Gradient.Stop(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom))
    }
}
#endif
