#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A detail view: the core's markdown as a page of text (headings, lists,
/// quotes, code), any text shown as it is under it, and its facts at the
/// side. The page is a text view of the system's own: selectable, copied
/// with ⌘C, read by VoiceOver.
struct DetailPage: View {
    let page: Contract.DetailView
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: 0) {
            PageText(text: MarkdownPage.attributed(markdown: page.markdown, text: page.text), label: page.title)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let metadata = page.metadata, !metadata.isEmpty {
                Rectangle().fill(ink.border).frame(width: Design.Size.panelBorder)
                    .accessibilityHidden(true)
                ScrollView {
                    MetadataList(entries: metadata.map { (label: $0.label, value: $0.value) })
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Design.Size.paneGap)
                        .padding(.bottom, Design.Size.fadeHeight)
                }
                .frame(width: Design.Size.detailWidth - Design.Size.panelBorder)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Information")
            }
        }
    }
}

/// A read-only `NSTextView` in its scroll view, dark as the panel is.
struct PageText: NSViewRepresentable {
    let text: NSAttributedString
    let label: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerKnobStyle = .light
        scroll.appearance = NSAppearance(named: .darkAqua)
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = false
            view.isRichText = true
            view.textContainerInset = NSSize(width: Design.Size.pageSide - Design.Size.inputGap, height: Design.Size.paneGap)
            view.linkTextAttributes = [
                .foregroundColor: Design.Color.title.nsColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .cursor: NSCursor.pointingHand,
            ]
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        // The fade's room under the last line.
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: Design.Size.fadeHeight, right: 0)
        if view.textStorage?.isEqual(to: text) != true {
            view.textStorage?.setAttributedString(text)
        }
        view.setAccessibilityLabel(label)
    }
}

/// The core's markdown as text styled by its blocks, in the design's
/// fonts: what `AttributedString(markdown:)` reads, one paragraph after
/// another, headings larger, list items marked, quotes indented and
/// quieter, code in the monospaced face on a field's tint.
@MainActor
enum MarkdownPage {
    static func attributed(markdown: String, text: String?) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        let parsed = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        var block: Int?
        var listItem: Int?
        for run in parsed.runs {
            var piece = String(parsed[run.range].characters)
            let kinds = run.presentationIntent?.components ?? []
            var face = Design.Font.body
            var code = false
            var quote = false
            var depth = 0
            var ordered = false
            var item: (identity: Int, ordinal: Int)?
            for component in kinds {
                switch component.kind {
                case .header(let level):
                    face = level <= 1 ? Design.Font.heading1 : level == 2 ? Design.Font.heading2 : Design.Font.heading3
                case .codeBlock:
                    code = true
                case .blockQuote:
                    quote = true
                case .listItem(let ordinal):
                    depth += 1
                    if item == nil { item = (component.identity, ordinal) }
                case .orderedList:
                    if item != nil, !ordered, depth == 1 { ordered = true }
                default:
                    break
                }
            }
            if code { piece = piece.trimmingCharacters(in: .newlines) }
            // A new block: on a line of its own, marked if it starts a list item.
            let identity = kinds.first?.identity
            if identity != block {
                if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: face.nsFont])) }
                block = identity
                if let item, item.identity != listItem {
                    listItem = item.identity
                    piece = (ordered ? "\(item.ordinal).\t" : "•\t") + piece
                }
            }
            let inline = run.inlinePresentationIntent ?? []
            var font = face.nsFont
            if code || inline.contains(.code) { font = DesignText.monospaced }
            if inline.contains(.stronglyEmphasized) {
                font = NSFont.systemFont(ofSize: font.pointSize, weight: .semibold)
            }
            if inline.contains(.emphasized) {
                font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: font.pointSize) ?? font
            }
            let indent = Design.Size.paneGap * CGFloat(depth + (quote ? 1 : 0))
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = face.lineHeight
            style.maximumLineHeight = face.lineHeight
            style.paragraphSpacing = Design.Size.paragraphGap
            style.firstLineHeadIndent = indent
            style.headIndent = item == nil ? indent : indent + Design.Size.rowGap
            if item != nil {
                style.tabStops = [NSTextTab(textAlignment: .left, location: indent + Design.Size.rowGap)]
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: (quote ? Design.Color.secondary : Design.Color.title).nsColor,
                .paragraphStyle: style,
            ]
            if code || inline.contains(.code) { attributes[.backgroundColor] = Design.Color.field.nsColor }
            if inline.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            out.append(NSAttributedString(string: piece, attributes: attributes))
        }
        // Text shown as it is, never read as markdown.
        if let text, !text.isEmpty {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = Design.Font.body.lineHeight
            style.maximumLineHeight = Design.Font.body.lineHeight
            if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
            out.append(NSAttributedString(string: text, attributes: [
                .font: DesignText.monospaced,
                .foregroundColor: Design.Color.title.nsColor,
                .paragraphStyle: style,
            ]))
        }
        return out
    }
}
#endif
