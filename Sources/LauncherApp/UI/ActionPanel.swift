#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import SwiftUI

/// The ⌘K panel's state: what it shows (the core lists the actions, filtered
/// by what is typed in its field), and its own field. ↑/↓ move the
/// selection, wrapping; ↵ runs the selected action; Esc closes it.
@MainActor
@Observable
final class ActionPanelModel {
    private(set) var shown: ActionsShown?
    @ObservationIgnored let field: KeyField
    @ObservationIgnored private var pointer = PointerWatch()
    /// What is typed in the panel's field, for the core to filter by.
    @ObservationIgnored var onFilter: (String) -> Void = { _ in }
    /// An action chosen to run (the core decides what it does, and whether
    /// it asks twice).
    @ObservationIgnored var onRun: (ActionsShown.Action) -> Void = { _ in }
    /// It closed (Esc, or ⌘K again): the keys go back to the search field.
    @ObservationIgnored var onClose: () -> Void = {}

    init(fonts: InterFonts?) {
        field = KeyField.styled(
            fonts: fonts, size: ActionPanelView.fieldStyle.size, weight: ActionPanelView.fieldStyle.weight,
            placeholder: "Search for actions…"
        )
        field.setAccessibilityLabel("Search actions")
        field.onText = { [weak self] text, composing in
            guard let self, !composing else { return }
            onFilter(text)
        }
        field.onCommand = { [weak self] command in self?.command(command) ?? false }
    }

    var isOpen: Bool { shown != nil }

    /// Opens with what the core listed, or shows its new list.
    func show(_ new: ActionsShown) {
        let opening = shown == nil
        shown = new
        if opening { field.stringValue = new.filter }
        keepSelectedInView()
    }

    /// The action waiting for its second ↵ ("Press ↵ Again to …"), or none.
    func setConfirming(_ action: String?) {
        guard var now = shown, now.confirming != action else { return }
        now.confirming = action
        shown = now
    }

    /// A new list for what is typed in its field: the selection back at the
    /// first row, what waits for a second ↵ kept.
    func list(_ new: ActionsShown) {
        guard let old = shown else { return show(new) }
        var next = new
        next.confirming = old.confirming
        shown = next
        keepSelectedInView()
    }

    func close() {
        guard shown != nil else { return }
        shown = nil
        field.stringValue = ""
        pointer.reset()
        onClose()
    }

    /// Moves the selection by `step`, wrapping, as the reference's ↑/↓.
    func move(_ step: Int) {
        guard var now = shown, !now.rows.isEmpty else { return }
        let count = now.rows.count
        now.selected = ((now.selected + step) % count + count) % count
        shown = now
        keepSelectedInView()
    }

    func select(_ index: Int) {
        guard var now = shown, now.rows.indices.contains(index), now.selected != index else { return }
        now.selected = index
        shown = now
        keepSelectedInView()
    }

    /// The pointer is over a row: it selects it only if it really moved
    /// (not a list scrolled under a still pointer).
    func hovered(_ index: Int) {
        let at = NSEvent.mouseLocation
        guard pointer.moved(x: at.x, y: at.y) else { return }
        select(index)
    }

    /// A click runs the row; a double click doesn't run what can't be
    /// undone a second time.
    func clicked(_ index: Int) {
        guard let now = shown, now.rows.indices.contains(index) else { return }
        let count = NSApplication.shared.currentEvent?.clickCount ?? 1
        if now.rows[index].isDestructive && count > 1 { return }
        select(index)
        runSelected()
    }

    func runSelected() {
        guard let now = shown, now.rows.indices.contains(now.selected) else { return }
        onRun(now.rows[now.selected])
    }

    private func command(_ command: FieldCommand) -> Bool {
        switch command {
        case .up: move(-1)
        case .down: move(1)
        case .enter: runSelected()
        case .escape: close()
        default: return false
        }
        return true
    }

    private func keepSelectedInView() {
        guard var now = shown else { return }
        let layout = ActionPanelView.layout(now, panel: CGSize(width: Tokens.Panel.width, height: Tokens.Panel.height))
        let rows = layout.groups.flatMap(\.rows)
        guard rows.indices.contains(now.selected) else { return }
        let top = rows[now.selected]
        now.scrollTop = ListRules.scrollNearest(
            offset: now.scrollTop, top: top, bottom: top + ActionPanelLayout.row, viewport: layout.listHeight,
            content: layout.contentHeight, paddingBottom: 0
        )
        shown = now
    }
}

/// The ⌘K panel (the reference's ActionPanel.tsx): over the bottom right of
/// the launcher, the item's name, the actions in their groups (a line
/// between groups, a heading where the group has one), each with its glyph,
/// its words (red for what can't be undone, "Press ↵ Again to …" while it
/// waits for the second ↵) and its key; "No actions" when nothing matches;
/// its field at the bottom.
struct ActionPanelView: View {
    let model: ActionPanelModel
    @Environment(\.displayScale) private var scale

    static let titleStyle = TextStyle(
        size: Tokens.FontSize.px11.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
    static let headingStyle = titleStyle
    static let rowStyle = TextStyle.row
    static let dangerStyle = TextStyle(
        size: Tokens.FontSize.px13.size, weight: Tokens.Weight.medium, color: Tokens.Color.red400
    )
    static let keyStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
    static let emptyStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: TextStyle.normalWeight, color: Tokens.Color.launcherSoft
    )
    static let fieldStyle = TextStyle(
        size: Tokens.FontSize.px13.size, weight: TextStyle.normalWeight, color: Tokens.Color.white
    )
    /// How far the field is moved so its text lies where Chromium's does
    /// (as `SearchField.cellCorrection`, for 13 pt).
    static let fieldCorrection = CGVector(dx: -2, dy: 1)
    static let glyph = Tokens.Spacing.s4
    static let glyphGap = Tokens.Spacing.s2

    static func layout(_ shown: ActionsShown, panel: CGSize) -> ActionPanelLayout {
        ActionPanelLayout(
            panel: (Double(panel.width), Double(panel.height)),
            groups: shown.sections.map { ($0.heading != nil, $0.actions.count) },
            titleLine: titleStyle.lineHeight, headingLine: headingStyle.lineHeight, emptyLine: emptyStyle.lineHeight
        )
    }

    var body: some View {
        GeometryReader { proxy in
            if let shown = model.shown {
                content(shown, panel: proxy.size)
            }
        }
    }

    private func content(_ shown: ActionsShown, panel: CGSize) -> some View {
        let layout = Self.layout(shown, panel: panel)
        let frame = CGRect(x: layout.frame.x, y: layout.frame.y, width: layout.frame.width, height: layout.frame.height)
        let scale = scale
        let border = Tokens.BorderWidth.px1
        let inset = CGFloat(ActionPanelLayout.titleInset)
        let listInset = CGFloat(ActionPanelLayout.listInset)
        let listX = frame.minX + border + listInset
        let listWidth = frame.width - 2 * (border + listInset)
        let listTop = frame.minY + CGFloat(layout.listTop)
        let listBottom = listTop + CGFloat(layout.listHeight)
        let top = listTop - CGFloat(shown.scrollTop)
        let rowHeight = CGFloat(ActionPanelLayout.row)
        let headingHeight = CGFloat(ActionPanelLayout.headingTop + ActionPanelLayout.headingBottom)
            + Self.headingStyle.lineHeight
        let fieldTop = frame.minY + CGFloat(layout.fieldTop)
        let fieldHeight = CGFloat(ActionPanelLayout.field)
        let fieldText = fieldTop + border + (fieldHeight - border - Self.fieldStyle.lineHeight) / 2
        let rows = layout.groups.flatMap(\.rows).map { top + CGFloat($0) }
        let headings = layout.groups.compactMap(\.heading).map { top + CGFloat($0) }
        let popup = Tokens.Shadow.popup.last
        let drawing = Self.drawing(shown, layout, frame: frame)
        return ZStack(alignment: .topLeading) {
            // The soft shadow under it (the ring is drawn with the rest).
            RoundedRectangle(cornerRadius: Tokens.Radius.xl, style: .circular)
                .fill(Tokens.Color.launcherMenu.color)
                .shadow(
                    color: popup?.color.color ?? .clear, radius: (popup?.blur ?? 0) / 2,
                    x: popup?.x ?? 0, y: popup?.y ?? 0
                )
                .frame(width: frame.width, height: frame.height)
                .padding(.leading, frame.minX)
                .padding(.top, frame.minY)
            Canvas { context, _ in
                context.withCGContext { cg in drawing.draw(in: cg, scale: scale) }
            }
            .frame(width: panel.width, height: panel.height)
            .allowsHitTesting(false)
            // Where the pointer selects and clicks run.
            ForEach(Array(rows.enumerated()), id: \.offset) { index, y in
                // Scrolled out of the list, a row takes no pointer.
                let seen = y + rowHeight > listTop && y < listBottom
                Color.clear
                    .frame(width: listWidth, height: rowHeight)
                    .contentShape(Rectangle())
                    .probe("action-row-\(index)")
                    .onContinuousHover { phase in
                        if case .active = phase { model.hovered(index) }
                    }
                    .onTapGesture { model.clicked(index) }
                    .allowsHitTesting(seen)
                    .padding(.leading, listX)
                    .padding(.top, y)
            }
            ForEach(Array(headings.enumerated()), id: \.offset) { index, y in
                Color.clear
                    .frame(width: listWidth, height: headingHeight)
                    .probe("action-heading-\(index)")
                    .padding(.leading, listX)
                    .padding(.top, y)
            }
            if shown.rows.isEmpty {
                // "No actions": the reference's empty line, a note.
                Color.clear
                    .frame(
                        width: listWidth,
                        height: Self.emptyStyle.lineHeight + 2 * CGFloat(ActionPanelLayout.emptyPadding)
                    )
                    .probe("note-0")
                    .padding(.leading, listX)
                    .padding(.top, listTop)
                    .allowsHitTesting(false)
            }
            Color.clear
                .frame(width: frame.width - 2 * border, height: CGFloat(layout.titleHeight))
                .probe("action-title")
                .padding(.leading, frame.minX + border)
                .padding(.top, frame.minY + border)
            ActionFilterField(field: model.field)
                .frame(width: frame.width - 2 * (border + inset), height: Self.fieldStyle.lineHeight)
                .padding(.leading, frame.minX + border + inset)
                .padding(.top, fieldText)
            Color.clear
                .frame(width: frame.width - 2 * border, height: fieldHeight)
                .probe("action-filter")
                .padding(.leading, frame.minX + border)
                .padding(.top, fieldTop)
                .allowsHitTesting(false)
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .probe("action-panel")
                .padding(.leading, frame.minX)
                .padding(.top, frame.minY)
                .allowsHitTesting(false)
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(shown.title)")
    }

    @MainActor
    /// A line box's top moved so its baseline lands on a whole point, as
    /// the reference's panel text sits (measured on the Mac: its title and
    /// rows, at fractional tops, have their baselines on whole points).
    static func whole(_ top: CGFloat, _ style: TextStyle) -> CGFloat {
        let baseline = TextFonts.baseline(style)
        return (top + baseline).rounded() - baseline
    }

    static func drawing(_ shown: ActionsShown, _ layout: ActionPanelLayout, frame: CGRect) -> Drawing {
        let drawing = Drawing()
        let border = Tokens.BorderWidth.px1
        let inset = CGFloat(ActionPanelLayout.titleInset)
        let radius = Tokens.Radius.xl
        // The hairline ring of its shadow, just outside its edge.
        if let ring = Tokens.Shadow.popup.first {
            drawing.add(.ring(frame, radius: radius, spread: ring.spread, color: ring.color.cgColor))
        }
        drawing.box(frame, radius: radius, fill: Tokens.Color.launcherMenu, line: Tokens.Color.launcherLine)
        // The item's name.
        drawing.text(
            shown.title, titleStyle, width: frame.width - 2 * (border + inset),
            at: CGPoint(x: frame.minX + border + inset, y: whole(frame.minY + border + CGFloat(ActionPanelLayout.titleTop), titleStyle))
        )
        // The list, clipped to its height and scrolled.
        let listInset = CGFloat(ActionPanelLayout.listInset)
        let listX = frame.minX + border + listInset
        let listWidth = frame.width - 2 * (border + listInset)
        let listTop = frame.minY + CGFloat(layout.listTop)
        let rowInset = CGFloat(ActionPanelLayout.rowInset)
        let height = CGFloat(ActionPanelLayout.row)
        let rightEdge = listX + listWidth - rowInset
        drawing.add(.clip(CGRect(
            x: frame.minX + border, y: listTop, width: frame.width - 2 * border, height: CGFloat(layout.listHeight)
        )))
        let top = listTop - CGFloat(shown.scrollTop)
        var index = 0
        for (section, group) in zip(shown.sections, layout.groups) {
            if let line = group.line {
                drawing.rule(
                    CGRect(x: listX, y: top + CGFloat(line), width: listWidth, height: border), Tokens.Color.launcherLine
                )
            }
            if let heading = group.heading, let words = section.heading {
                drawing.text(
                    words, headingStyle, width: listWidth - 2 * rowInset,
                    at: CGPoint(x: listX + rowInset, y: whole(top + CGFloat(heading + ActionPanelLayout.headingTop), headingStyle))
                )
            }
            for (action, rowTop) in zip(section.actions, group.rows) {
                let y = top + CGFloat(rowTop)
                if index == shown.selected {
                    drawing.box(
                        CGRect(x: listX, y: y, width: listWidth, height: height), radius: Tokens.Radius.lg,
                        fill: Tokens.Color.launcherActive
                    )
                }
                let style = action.isDestructive ? dangerStyle : rowStyle
                let glyphX = listX + rowInset
                addGlyph(action.id, at: CGPoint(x: glyphX, y: y + (height - glyph) / 2), color: style.color, to: drawing)
                let textX = glyphX + glyph + glyphGap
                var textWidth = rightEdge - textX
                if let key = action.shortcut {
                    let keyWidth = TextFonts.width(key, keyStyle)
                    drawing.text(
                        key, keyStyle, width: keyWidth,
                        at: CGPoint(x: rightEdge - keyWidth, y: whole(y + (height - keyStyle.lineHeight) / 2, keyStyle))
                    )
                    textWidth -= keyWidth + glyphGap
                }
                drawing.text(
                    shown.text(of: action), style, width: textWidth,
                    at: CGPoint(x: textX, y: whole(y + (height - style.lineHeight) / 2, style))
                )
                index += 1
            }
        }
        if shown.rows.isEmpty {
            drawing.text(
                "No actions", emptyStyle, width: listWidth - 2 * rowInset,
                at: CGPoint(x: listX + rowInset, y: whole(listTop + CGFloat(ActionPanelLayout.emptyPadding), emptyStyle))
            )
        }
        drawing.add(.unclip)
        // The line over the field.
        drawing.rule(
            CGRect(
                x: frame.minX + border, y: frame.minY + CGFloat(layout.fieldTop),
                width: frame.width - 2 * border, height: border
            ),
            Tokens.Color.launcherLine
        )
        return drawing
    }

    /// An action's glyph (art.json's `glyphs`), 16 pt, in its words' colour.
    @MainActor
    static func addGlyph(_ id: String, at origin: CGPoint, color: TokenColor, to drawing: Drawing) {
        guard let glyphs = ArtStore.shared?.glyphs, let d = glyphs.paths[id] else { return }
        drawing.add(.strokes(
            ArtStore.path(d), origin: origin, scale: glyph / CGFloat(glyphs.viewBox[2]), color: color.cgColor,
            lineWidth: CGFloat(glyphs.lineWidth)
        ))
    }
}

/// The ⌘K panel's field: a `KeyField` placed as the search field is, its
/// text on Chromium's baseline for 13 pt.
struct ActionFilterField: NSViewRepresentable {
    let field: KeyField

    func makeNSView(context: Context) -> FieldBox {
        FieldBox(field: field, correction: ActionPanelView.fieldCorrection)
    }

    func updateNSView(_ view: FieldBox, context: Context) {}
}
#endif
