#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// Everything drawn in the panel, as the owner's design lays it out
/// (design/launcher-spec.md): the search bar at the top, the list under it
/// to the bottom, and over the list's bottom the fade with the footer's
/// pills in it; the panel's fill, 1 pt border and 14 pt corners round it
/// all. Dark whatever the appearance; Increase Contrast and Reduce
/// Transparency apply on top (`PanelInk`).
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
        let shape = RoundedRectangle(cornerRadius: Design.Size.panelRadius, style: .circular)
        let open = state.notice == nil ? views.top : nil
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                SearchRow(field: field, state: state, view: open, onUnpin: onUnpin, onBack: { views.onBack() })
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
                BottomFade()
                if let open {
                    FooterView(
                        footer: Self.footer(open, note: results.shown.footer?.said),
                        onEntry: { _ in views.onSubmit() }, filter: views.filter)
                    .padding(.bottom, Design.Size.footerBottom)
                } else {
                    FooterView(
                        footer: results.shown.footer ?? FooterShown(), onEntry: onFooterEntry, filter: state.filter
                    )
                    .padding(.bottom, Design.Size.footerBottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .background(shape.fill(ink.fill))
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.border, lineWidth: Design.Size.panelBorder).allowsHitTesting(false))
    }
}

extension PanelBody {
    /// A view's footer: a form's button that sends it (⌘↵), and the note
    /// a run left. (What a list view's rows do is the core's to say; it
    /// sends no footer for them yet.)
    static func footer(_ open: OpenView, note: String?) -> FooterShown {
        if case .form(let form) = open.view {
            return FooterShown(said: note, entries: [FooterShown.Entry(label: form.submit, keys: ["⌘", "↵"])])
        }
        return FooterShown(said: note, entries: [])
    }
}

/// The fade over the list's bottom: the panel's fill from clear to 92% at
/// 60% of the way down, to all of it at the bottom.
struct BottomFade: View {
    @Environment(\.panelInk) private var ink

    var body: some View {
        let stops = Design.Gradient.bottomFade.map { stop in
            // With Reduce Transparency the panel is opaque: so is the fade's end.
            Gradient.Stop(color: ink.opaque && stop.location == 1 ? ink.fill : stop.color.color, location: stop.location)
        }
        LinearGradient(gradient: Gradient(stops: stops), startPoint: .top, endPoint: .bottom)
            .frame(height: Design.Size.fadeHeight)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
