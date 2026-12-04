#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// In place of the rows while there is no core to ask: what is wrong, in
/// plain words, and Open Offlane where that would help. The panel's type
/// and colours, and a standard button.
struct AwayNoticeView: View {
    let notice: AwayNotice
    var onOpen: () -> Void = {}
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(spacing: Design.Size.searchGap) {
            if notice.kind == .connecting {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Connecting")
            } else {
                Image(systemName: notice.kind == .notFound ? "questionmark.app" : "bolt.horizontal.circle")
                    .font(.largeTitle)
                    .foregroundStyle(ink.secondary)
                    .accessibilityHidden(true)
            }
            Text(notice.title)
                .font(Design.Font.notice.font)
                .foregroundStyle(ink.title)
            if let detail = notice.detail {
                Text(detail)
                    .font(Design.Font.body.font)
                    .lineSpacing(Design.Font.body.extraLeading(natural: PanelText.lineHeight(Design.Font.body.nsFont)))
                    .foregroundStyle(ink.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Tokens.Spacing.s64 + Tokens.Spacing.s52)
            }
            if notice.offersOpen {
                Button(AwayNotice.openTitle, action: onOpen)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, Design.Size.listTop)
                    .accessibilityHint("Opens Offlane, which the launcher searches through")
                    .accessibilityIdentifier(PanelControl.openOfflane.identifier())
            }
        }
        .padding(Tokens.Spacing.s8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(notice.title)
    }
}
#endif
