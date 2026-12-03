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

    init() {
        field = KeyField.plain(font: PanelText.body, placeholder: "Search for actions…", label: "Search actions")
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

/// The ⌘K panel: over the bottom right of the launcher, the item's name,
/// the actions in their groups (a line between groups, a heading where the
/// group has one), each with its glyph, its words (red for what can't be
/// undone, "Press ↵ Again to …" while it waits for the second ↵) and its
/// key; "No actions" when nothing matches; its field at the bottom. System
/// text; it becomes a menu later in the rework.
struct ActionPanelView: View {
    let model: ActionPanelModel

    static func layout(_ shown: ActionsShown, panel: CGSize) -> ActionPanelLayout {
        ActionPanelLayout(
            panel: (Double(panel.width), Double(panel.height)),
            groups: shown.sections.map { ($0.heading != nil, $0.actions.count) },
            titleLine: Double(PanelText.lineHeight(.subheadline)),
            headingLine: Double(PanelText.lineHeight(.subheadline)),
            emptyLine: Double(PanelText.lineHeight(.callout))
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
        let border = Tokens.BorderWidth.px1
        let inner = frame.width - 2 * border
        let inset = CGFloat(ActionPanelLayout.titleInset)
        let listInset = CGFloat(ActionPanelLayout.listInset)
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.xl, style: .continuous)
        let popup = Tokens.Shadow.popup.last
        return VStack(alignment: .leading, spacing: 0) {
            Text(shown.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, inset)
                .padding(.top, CGFloat(ActionPanelLayout.titleTop))
                .frame(width: inner, height: CGFloat(layout.titleHeight), alignment: .topLeading)
            ActionList(model: model, shown: shown, layout: layout, width: inner - 2 * listInset)
                .padding(.horizontal, listInset)
                .frame(width: inner, height: CGFloat(layout.listHeight), alignment: .topLeading)
                .clipped()
            Divider()
            ActionFilterField(field: model.field)
                .padding(.horizontal, inset)
                .frame(width: inner, height: CGFloat(ActionPanelLayout.field) - border)
        }
        .padding(border)
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .background(
            shape.fill(Color(nsColor: .windowBackgroundColor))
                .shadow(
                    color: popup?.color.color ?? .clear, radius: (popup?.blur ?? 0) / 2,
                    x: popup?.x ?? 0, y: popup?.y ?? 0
                )
        )
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: border))
        .padding(.leading, frame.minX)
        .padding(.top, frame.minY)
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(shown.title)")
    }
}

/// The ⌘K panel's list: its lines, headings and rows where the layout puts
/// them, scrolled. A row scrolled out of sight takes no pointer.
struct ActionList: View {
    let model: ActionPanelModel
    let shown: ActionsShown
    let layout: ActionPanelLayout
    let width: CGFloat

    /// One thing in the list at its top, in the list's content.
    struct Placed: Identifiable {
        enum Kind {
            case line
            case heading(String)
            case row(Int, ActionsShown.Action)
        }

        let id: Int
        let y: CGFloat
        let kind: Kind
    }

    var placed: [Placed] {
        var all: [Placed] = []
        var index = 0
        for (section, group) in zip(shown.sections, layout.groups) {
            if let line = group.line { all.append(Placed(id: all.count, y: CGFloat(line), kind: .line)) }
            if let heading = group.heading, let words = section.heading {
                all.append(Placed(id: all.count, y: CGFloat(heading), kind: .heading(words)))
            }
            for (action, top) in zip(section.actions, group.rows) {
                all.append(Placed(id: all.count, y: CGFloat(top), kind: .row(index, action)))
                index += 1
            }
        }
        return all
    }

    var body: some View {
        let scroll = CGFloat(shown.scrollTop)
        let rowHeight = CGFloat(ActionPanelLayout.row)
        let rowInset = CGFloat(ActionPanelLayout.rowInset)
        let visible = CGFloat(layout.listHeight)
        ZStack(alignment: .topLeading) {
            ForEach(placed) { place in
                switch place.kind {
                case .line:
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: width, height: Tokens.BorderWidth.px1)
                        .padding(.top, place.y)
                case .heading(let words):
                    Text(words)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, rowInset)
                        .padding(.top, place.y + CGFloat(ActionPanelLayout.headingTop))
                case .row(let index, let action):
                    let seen = place.y - scroll + rowHeight > 0 && place.y - scroll < visible
                    ActionRow(
                        action: action, text: shown.text(of: action), selected: index == shown.selected, width: width
                    )
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active = phase { model.hovered(index) }
                    }
                    .onTapGesture { model.clicked(index) }
                    .allowsHitTesting(seen)
                    .padding(.top, place.y)
                }
            }
            if shown.rows.isEmpty {
                Text("No actions")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, rowInset)
                    .padding(.top, CGFloat(ActionPanelLayout.emptyPadding))
            }
        }
        .frame(width: width, alignment: .topLeading)
        .padding(.top, -scroll)
        .frame(width: width, height: visible, alignment: .topLeading)
    }
}

/// One action: its glyph, its words (red for what can't be undone) and its
/// key, on the system's selection colour when selected.
struct ActionRow: View {
    let action: ActionsShown.Action
    let text: String
    let selected: Bool
    let width: CGFloat
    @Environment(\.panelIsKey) private var isKey

    var body: some View {
        let onAccent = selected && isKey
        let tint = onAccent ? Selection.onAccent : (action.isDestructive ? Color(nsColor: .systemRed) : Color.primary)
        HStack(spacing: Tokens.Spacing.s2) {
            ActionGlyph(id: action.id, color: tint)
            Text(text)
                .font(.body)
                .foregroundStyle(tint)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let key = action.shortcut {
                Text(key)
                    .font(.callout)
                    .foregroundStyle(Selection.soft(onAccent: onAccent))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, CGFloat(ActionPanelLayout.rowInset))
        .frame(width: width, height: CGFloat(ActionPanelLayout.row))
        .modifier(SelectionInk(onAccent: onAccent))
        .background {
            if selected {
                RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                    .fill(Selection.band(emphasized: isKey))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(action.shortcut ?? "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
    }
}

/// The ⌘K panel's field, centred down its band.
struct ActionFilterField: NSViewRepresentable {
    let field: KeyField

    func makeNSView(context: Context) -> FieldBox { FieldBox(field: field) }
    func updateNSView(_ view: FieldBox, context: Context) {}
}
#endif
