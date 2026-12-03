#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// Everything drawn over the panel's material: the search row at the top
/// and the results under it, the footer over the list's end, and the ⌘K
/// panel over all of it. Light or dark as the person's appearance is.
struct PanelView: View {
    let field: KeyField
    let state: PanelState
    let results: ResultsModel
    let actions: ActionPanelModel
    var onUnpin: () -> Void = {}

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                SearchRow(field: field, state: state, onUnpin: onUnpin)
                if let notice = state.notice {
                    AwayNoticeView(notice: notice, onOpen: state.onOpenOfflane)
                } else {
                    ResultList(model: results)
                }
            }
            if state.notice == nil, let footer = results.shown.footer {
                FooterView(footer: footer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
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
