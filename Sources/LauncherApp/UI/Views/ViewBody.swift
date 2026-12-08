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
        case .grid(let grid):
            GridPage(views: views, open: open, grid: grid)
        case .unknown:
            // A kind this launcher doesn't know: said, not left blank.
            NoteView(note: ResultsShown.Note(text: "This Launcher Can’t Show This View", kind: .empty))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A list view (ListView.tsx): its rows as the search's are drawn, and its
/// selected row's detail at the side (w-64, border-l) when it asks.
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
                width: side ? Look.panelWidth - Look.sideWidth : Look.panelWidth)
            if side {
                Rectangle().fill(ink.line).frame(width: Look.line)
                    .accessibilityHidden(true)
                DetailPane(item: views.top?.selectedItem)
                    .frame(width: Look.sideWidth - Look.line)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The selected row's detail, at the side (ListView.tsx's DetailPane, px-4
/// pb-14, the small text): its picture or colour (mt-3, a continuous code
/// block corner and a line), its text as it is (mono, leading-relaxed),
/// and its facts under a line (mt-3 border-t pt-1, each py-1.5); only
/// what the core sent for it.
struct DetailPane: View {
    let item: Contract.LauncherItem?
    @Environment(\.panelInk) private var ink

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let detail = item?.detail {
                    let shape = RoundedRectangle(cornerRadius: Look.sampleRadius, style: .continuous)
                    if let image = detail.image, let picture = DataURL.image(image) {
                        Image(nsImage: picture)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: Look.sampleHeight)
                            .clipShape(shape)
                            .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
                            .padding(.top, Look.sideGap)
                            .accessibilityLabel(item?.title ?? "")
                    } else if let colour = detail.colour, let swatch = CSSColour.parse(colour) {
                        shape.fill(swatch)
                            .frame(height: Look.swatchHeight)
                            .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
                            .padding(.top, Look.sideGap)
                            .accessibilityLabel(colour)
                    }
                    if let text = detail.text {
                        Text(text)
                            .font(Font(PanelText.mono(Look.Font.sideText) as CTFont))
                            .foregroundStyle(ink.ink)
                            .lineSpacing(Look.Font.sideText.extraLeading(natural: PanelText.lineHeight(PanelText.mono(Look.Font.sideText))))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Look.sideGap)
                    }
                    Rectangle().fill(ink.line).frame(height: Look.line)
                        .padding(.top, Look.sideGap)
                        .accessibilityHidden(true)
                    MetadataList(entries: detail.metadata.map { (label: $0.label, value: $0.value) }, padding: Look.factPadding)
                        .padding(.top, Look.menuGroupGap)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Look.sidePadding)
            .padding(.bottom, Look.sideBottom)
        }
        .scrollIndicators(.automatic)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Detail")
    }
}

/// Facts as label over value (a dl: dt soft, dd ink, the small text), each
/// value selectable, each fact `padding` above and below.
struct MetadataList: View {
    let entries: [(label: String, value: String)]
    var padding = Look.factsGap
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.label).launcherText(Look.Font.small, ink.soft)
                    Text(entry.value)
                        .font(Look.Font.small.font)
                        .foregroundStyle(ink.ink)
                        .lineSpacing(Look.Font.small.extraLeading(natural: PanelText.lineHeight(Look.Font.small.nsFont)))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, padding)
                // One fact: its label, then its value, as text.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.label)
                .accessibilityValue(entry.value)
                .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}
#endif
