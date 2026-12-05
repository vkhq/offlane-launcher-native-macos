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
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                SearchRow(
                    field: field, state: state, view: open, views: views, onUnpin: onUnpin, onBack: { views.onBack() },
                    onPreviewHeld: { state.onPreviewHeld() }, onReleaseHeld: { state.onReleaseHeld() })
                if let notice = state.notice {
                    AwayNoticeView(notice: notice, onOpen: state.onOpenOfflane)
                } else if let open {
                    ViewBody(views: views, open: open, isKey: state.isKey)
                        .frame(maxHeight: .infinity)
                } else {
                    ResultList(model: results, isKey: state.isKey)
                        .frame(maxHeight: .infinity)
                }
            }
            // VoiceOver reads the field and the rows, then the bar over them.
            .accessibilitySortPriority(1)
            if state.notice == nil {
                if let open {
                    if case .form = open.view {
                        FormBar(views: views, open: open, note: results.shown.footer?.said)
                    } else {
                        FooterView(footer: open.footer(note: results.shown.footer?.said), onEntry: { views.entry($0) })
                    }
                } else {
                    FooterView(footer: results.shown.footer ?? FooterShown(), onEntry: onFooterEntry)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .background(shape.fill(ink.tint))
        .clipShape(shape)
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
