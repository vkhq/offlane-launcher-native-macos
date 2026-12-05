#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// In place of the rows while there is no core to ask: what is wrong, in
/// plain words, and Open Offlane where that would help. The launcher's type
/// and colours (it has no counterpart in the Electron launcher's CSS), and a standard button.
struct AwayNoticeView: View {
    let notice: AwayNotice
    var onOpen: () -> Void = {}
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(spacing: Look.searchGap) {
            if notice.kind == .connecting {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Connecting")
            } else {
                Image(systemName: notice.kind == .notFound ? "questionmark.app" : "bolt.horizontal.circle")
                    .font(.largeTitle)
                    .foregroundStyle(ink.soft)
                    .accessibilityHidden(true)
            }
            Text(notice.title)
                .launcherText(Look.Font.title, ink.ink)
            if let detail = notice.detail {
                Text(detail)
                    .font(Look.Font.body.font)
                    .lineSpacing(Look.Font.body.extraLeading(natural: PanelText.lineHeight(Look.Font.body.nsFont)))
                    .foregroundStyle(ink.soft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Tokens.Spacing.s64 + Tokens.Spacing.s52)
            }
            if notice.offersOpen {
                Button(AwayNotice.openTitle, action: onOpen)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, Look.searchGap)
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
