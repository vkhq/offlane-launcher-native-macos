#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// What a view the core opened shows under the search bar: a list (with
/// the selected row's detail at the side if it asks), a page of text, or
/// a form. The search bar over it has the Back button and the list's own
/// field or the view's title (`SearchRow`).
struct ViewBody: View {
    let views: ViewsModel
    let open: OpenView
    let isKey: Bool

    var body: some View {
        switch open.view {
        case .list(let list):
            ViewList(views: views, list: list, isKey: isKey)
        case .detail(let page):
            DetailPage(page: page)
        case .form(let form):
            FormPage(views: views, form: form)
        case .unknown:
            // A kind this launcher doesn't know: said, not left blank.
            NoteView(note: ResultsShown.Note(text: "This Launcher Can’t Show This View", kind: .empty))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A list view: its rows as the search's are drawn, and its selected row's
/// detail at the side when it asks for that.
struct ViewList: View {
    let views: ViewsModel
    let list: Contract.ListView
    let isKey: Bool
    @Environment(\.panelInk) private var ink

    var body: some View {
        let side = list.detail == "side"
        HStack(spacing: 0) {
            ResultList(
                model: views.results, isKey: isKey,
                width: side ? Design.Size.panelWidth - Design.Size.detailWidth : Design.Size.panelWidth)
            if side {
                Rectangle().fill(ink.border).frame(width: Design.Size.panelBorder)
                    .accessibilityHidden(true)
                DetailPane(item: views.top?.selectedItem)
                    .frame(width: Design.Size.detailWidth - Design.Size.panelBorder)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The selected row's detail, at the side: its picture or colour, its text,
/// and facts about it; only what the core sent for it.
struct DetailPane: View {
    let item: Contract.LauncherItem?
    @Environment(\.panelInk) private var ink

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Size.paneGap) {
                if let detail = item?.detail {
                    if let image = detail.image, let picture = DataURL.image(image) {
                        Image(nsImage: picture)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: Design.Size.detailWidth / 2)
                            .clipShape(RoundedRectangle(cornerRadius: Design.Size.rowRadius, style: .circular))
                            .accessibilityLabel(item?.title ?? "")
                    } else if let colour = detail.colour, let swatch = CSSColour.parse(colour) {
                        RoundedRectangle(cornerRadius: Design.Size.rowRadius, style: .circular)
                            .fill(swatch)
                            .frame(height: Design.Size.answerHeight)
                            .overlay(
                                RoundedRectangle(cornerRadius: Design.Size.rowRadius, style: .circular)
                                    .strokeBorder(ink.border, lineWidth: Design.Size.panelBorder))
                            .accessibilityLabel(colour)
                    }
                    if let text = detail.text {
                        Text(text)
                            .font(Font(DesignText.monospaced as CTFont))
                            .foregroundStyle(ink.title)
                            .lineSpacing(Design.Font.body.lineHeight - Design.Font.body.size)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    MetadataList(entries: detail.metadata.map { (label: $0.label, value: $0.value) })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Design.Size.paneGap)
            .padding(.top, Design.Size.paneGap)
            .padding(.bottom, Design.Size.fadeHeight)
        }
        .scrollIndicators(.automatic)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Detail")
    }
}

/// Facts as label over value, each value selectable.
struct MetadataList: View {
    let entries: [(label: String, value: String)]
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Size.paneGap) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: Design.Size.inputGap) {
                    Text(entry.label).designText(Design.Font.body, ink.secondary)
                    Text(entry.value)
                        .font(Design.Font.body.font)
                        .foregroundStyle(ink.title)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // One fact: its label, then its value, as text.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.label)
                .accessibilityValue(entry.value)
                .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}

/// Text faces a view uses beside the design's.
@MainActor
enum DesignText {
    /// Code and text shown as it is: the system's monospaced face at the
    /// body's size.
    static let monospaced = NSFont.monospacedSystemFont(ofSize: Design.Font.body.size, weight: .regular)
}
#endif
