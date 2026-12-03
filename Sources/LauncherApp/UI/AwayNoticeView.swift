#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// In place of the rows while there is no core to ask: what is wrong, in
/// plain words, and Open Offlane where that would help. System text styles
/// and a standard button.
struct AwayNoticeView: View {
    let notice: AwayNotice
    var onOpen: () -> Void = {}

    var body: some View {
        VStack(spacing: Tokens.Spacing.s3) {
            if notice.kind == .connecting {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: notice.kind == .notFound ? "questionmark.app" : "bolt.horizontal.circle")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(notice.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            if let detail = notice.detail {
                Text(detail)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Tokens.Spacing.s64 + Tokens.Spacing.s52)
            }
            if notice.offersOpen {
                Button(AwayNotice.openTitle, action: onOpen)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, Tokens.Spacing.s1)
                    .accessibilityHint("Opens Offlane, which the launcher searches through")
            }
        }
        .padding(Tokens.Spacing.s8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(notice.title)
    }
}
#endif
