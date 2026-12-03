#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// Everything drawn over the panel's material: the search row at the top,
/// the results under it in their scroll view, the bar at the bottom, and
/// the ⌘K panel over all of it. Light or dark as the person's appearance is.
struct PanelView: View {
    let field: KeyField
    let state: PanelState
    let results: ResultsModel
    let actions: ActionPanelModel
    var onUnpin: () -> Void = {}
    /// One of the bar's actions was clicked.
    var onFooterEntry: (FooterShown.Entry) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                SearchRow(field: field, state: state, onUnpin: onUnpin)
                if let notice = state.notice {
                    AwayNoticeView(notice: notice, onOpen: state.onOpenOfflane)
                } else {
                    // Hairlines at the list's ends, over it (they take no
                    // room from it).
                    ResultList(model: results, isKey: state.isKey)
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .top) { Divider() }
                        .overlay(alignment: .bottom) { Divider() }
                    FooterView(footer: results.shown.footer ?? FooterShown(), onEntry: onFooterEntry)
                }
            }
            ActionPanelView(model: actions)
        }
        // The window's title bar is hidden: the content fills it all.
        .ignoresSafeArea()
        // The selection is emphasized while the panel has the keys.
        .environment(\.panelIsKey, state.isKey)
    }
}
#endif
