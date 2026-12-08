#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A detail view (DetailView.tsx): the core's markdown as a page of text
/// (px-5 pb-6, the body's size, leading-relaxed; headings, lists, quotes,
/// code), any text shown as it is under it, and its facts at the side (w-52,
/// border-l, px-4 pb-4, the small text). The page is a text view of the
/// system's own: selectable, copied with ⌘C, read by VoiceOver.
struct DetailPage: View {
    let page: Contract.DetailView
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: 0) {
            PageText(text: MarkdownPage.attributed(markdown: page.markdown, text: page.text), label: page.title)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let metadata = page.metadata, !metadata.isEmpty {
                Rectangle().fill(ink.line).frame(width: Look.line)
                    .accessibilityHidden(true)
                ScrollView {
                    MetadataList(entries: metadata.map { (label: $0.label, value: $0.value) }, padding: Look.factsGap)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Look.factsSide)
                        .padding(.bottom, Look.factsBottom)
                }
                .frame(width: Look.factsWidth - Look.line)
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
        // TextKit 1: only it draws text blocks (a quote's line, a code
        // block's fill); TextKit 2 leaves them out without a word.
        let scroll = NSScrollView()
        let made = NSTextView(usingTextLayoutManager: false)
        made.minSize = .zero
        made.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        made.isVerticallyResizable = true
        made.isHorizontallyResizable = false
        made.autoresizingMask = [.width]
        made.textContainer?.widthTracksTextView = true
        scroll.documentView = made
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
            // px-5; the text container's own 5 pt of padding is taken off.
            view.textContainer?.lineFragmentPadding = 0
            view.textContainerInset = NSSize(width: Look.pageSide, height: 0)
            view.linkTextAttributes = [
                .foregroundColor: Tokens.Launcher.Color.ink.nsColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: Tokens.Launcher.Color.line.nsColor,
                .cursor: NSCursor.pointingHand,
            ]
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        // pb-6 under the last line.
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: Look.pageBottom, right: 0)
        if view.textStorage?.isEqual(to: text) != true {
            view.textStorage?.setAttributedString(text)
        }
        view.setAccessibilityLabel(label)
    }
}

/// The core's markdown as text styled by its blocks, as DetailView.tsx's
/// components style them: what `AttributedString(markdown:)` reads, one
/// paragraph after another (my-2), headings in their sizes and semibold
/// with their own room, list items marked and indented (pl-5, my-1),
/// quotes soft behind a 2 pt line (pl-3), code in the monospaced face on
/// the active white (blocks p-3).
@MainActor
enum MarkdownPage {
    static func attributed(markdown: String, text: String?) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        let parsed = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        var block: Int?
        var listItem: Int?
        // Margins between blocks collapse, as the page's do: the room
        // between two is the larger of the one's bottom and the next's top,
        // not both. `lastAfter` is the block before's bottom; `blockBefore`
        // the room over the block being written.
        var lastAfter: CGFloat = 0
        var blockBefore: CGFloat = 0
        let ink = Tokens.Launcher.Color.self
        for run in parsed.runs {
            var piece = String(parsed[run.range].characters)
            let kinds = run.presentationIntent?.components ?? []
            var face = Look.Font.page
            var before = Look.paragraphGap
            var after = Look.paragraphGap
            var code = false
            var quote = false
            var depth = 0
            var ordered = false
            var item: (identity: Int, ordinal: Int)?
            for component in kinds {
                switch component.kind {
                case .header(let level):
                    switch level {
                    case ...1: (face, before, after) = (Look.Font.heading1, Look.heading1Top, Look.paragraphGap)
                    case 2: (face, before, after) = (Look.Font.heading2, Look.heading2Top, Look.heading2Bottom)
                    default: (face, before, after) = (Look.Font.heading3, Look.heading3Top, Look.heading3Bottom)
                    }
                case .codeBlock:
                    code = true
                case .blockQuote:
                    quote = true
                case .listItem(let ordinal):
                    depth += 1
                    if item == nil { item = (component.identity, ordinal) }
                    (before, after) = (Look.itemGap, Look.itemGap)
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
                // The page's first block keeps a heading's own space
                // above it, whichever its level (mt-1, mt-4, mt-3).
                let heading = kinds.contains { component in
                    if case .header = component.kind { return true }
                    return false
                }
                let top = out.length > 0 || heading ? before : 0
                blockBefore = out.length > 0 ? max(top - lastAfter, 0) : top
                lastAfter = after
                if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: face.nsFont])) }
                block = identity
                if let item, item.identity != listItem {
                    listItem = item.identity
                    piece = (ordered ? "\(item.ordinal).\t" : "•\t") + piece
                }
            }
            let inline = run.inlinePresentationIntent ?? []
            var font = face.nsFont
            if code || inline.contains(.code) { font = PanelText.mono(Look.Font.pageCode) }
            if inline.contains(.stronglyEmphasized) {
                font = LauncherFonts.inter(size: font.pointSize, weight: Look.bold)
            }
            let indent = Look.listIndent * CGFloat(depth) + (quote ? Look.quoteIndent + Look.quoteLine : 0)
            let style = NSMutableParagraphStyle()
            let line = code ? Look.Font.pageCode.lineHeight : face.lineHeight
            style.minimumLineHeight = line
            style.maximumLineHeight = line
            style.paragraphSpacingBefore = blockBefore
            style.paragraphSpacing = after
            style.firstLineHeadIndent = item == nil ? indent : indent - Look.listIndent
            style.headIndent = indent
            if item != nil {
                style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            }
            if code || quote {
                // A block of code on the active white, p-3; a quote behind
                // its line.
                let box = NSTextBlock()
                if code {
                    box.backgroundColor = ink.active.nsColor
                    box.setWidth(Look.codePadding, type: .absoluteValueType, for: .padding)
                } else {
                    box.setBorderColor(ink.line.nsColor, for: .minX)
                    box.setWidth(Look.quoteLine, type: .absoluteValueType, for: .border, edge: .minX)
                    box.setWidth(Look.quoteIndent, type: .absoluteValueType, for: .padding, edge: .minX)
                }
                style.textBlocks = [box]
                style.firstLineHeadIndent = 0
                style.headIndent = 0
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: (quote ? ink.soft : ink.ink).nsColor,
                .paragraphStyle: style,
            ]
            // Italic: Inter here has no italic face; slanted, as the page's is.
            if inline.contains(.emphasized) { attributes[.obliqueness] = 0.2 }
            if inline.contains(.code) && !code { attributes[.backgroundColor] = ink.active.nsColor }
            if inline.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            out.append(NSAttributedString(string: piece, attributes: attributes))
        }
        // Text shown as it is, never read as markdown: a block of code.
        if let text, !text.isEmpty {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = Look.Font.pageCode.lineHeight
            style.maximumLineHeight = Look.Font.pageCode.lineHeight
            style.paragraphSpacingBefore = out.length > 0 ? max(Look.paragraphGap - lastAfter, 0) : 0
            let box = NSTextBlock()
            box.backgroundColor = ink.active.nsColor
            box.setWidth(Look.codePadding, type: .absoluteValueType, for: .padding)
            style.textBlocks = [box]
            if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
            out.append(NSAttributedString(string: text, attributes: [
                .font: PanelText.mono(Look.Font.pageCode),
                .foregroundColor: ink.ink.nsColor,
                .paragraphStyle: style,
            ]))
        }
        return out
    }
}
#endif
