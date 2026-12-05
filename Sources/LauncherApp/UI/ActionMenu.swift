#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import SwiftUI

/// ⌘K: the core's actions for the selected row in a panel drawn as the
/// Electron launcher's ActionPanel is (over the bottom right of the
/// launcher, 320 wide, a continuous 12 pt corner, a line and the menu
/// shadow): the item's name, the core's groups with their headings and
/// lines, each action with its glyph and key, then a filter field. The
/// keys stay in the filter: ↑ ↓ go round, ↵ runs, Esc (or ⌘K) closes it;
/// typing asks the core for the actions again and selects the first whose
/// name begins with what is typed. VoiceOver has a menu and its items.
/// An action the core asks for twice says so in its row ("Press ↵ Again
/// to …"), and ↵ again asks.
///
/// "Open" lasts from the core's list until the core's answer to the
/// chosen action, or until it closes.
@MainActor
@Observable
final class ActionMenuModel {
    private(set) var shown: ActionsShown?
    /// The selected action's place among all the list's rows.
    private(set) var selected = 0
    /// An action was chosen (the core decides what it does, and whether it
    /// asks twice).
    @ObservationIgnored var onRun: (ActionsShown.Action) -> Void = { _ in }
    /// It closed with nothing to run: the keys go back to the search field.
    @ObservationIgnored var onClose: () -> Void = {}
    /// What is typed in its filter, for the core to list for.
    @ObservationIgnored var onFilter: (String) -> Void = { _ in }
    /// Puts the panel up, or takes it down (the launcher places it; tests
    /// keep it).
    @ObservationIgnored var present: (ActionPanelView) -> Void = { _ in }
    @ObservationIgnored var dismiss: (ActionPanelView) -> Void = { _ in }

    /// The panel while it is up.
    @ObservationIgnored private(set) var view: ActionPanelView?

    var isOpen: Bool { shown != nil }

    var entries: [ActionPanelEntry] { shown.map(ActionPanelEntry.entries(for:)) ?? [] }

    /// Opens with what the core listed.
    func show(_ new: ActionsShown) {
        shown = new
        selected = Self.clamp(new.selected, new.rows.count)
        let view = self.view ?? ActionPanelView(model: self)
        self.view = view
        view.update()
        present(view)
    }

    /// A new list from the core while it is open (for what is typed, or a
    /// reconnection): the first whose name begins with what is typed is
    /// selected.
    func list(_ new: ActionsShown) {
        guard let old = shown else { return show(new) }
        var next = new
        if next.confirming == nil { next.confirming = old.confirming }
        shown = next
        selected = MenuKeyEffect.typeSelect(next.rows.map(\.title), typed: view?.filterText ?? next.filter)
        view?.update()
    }

    /// The core waits for the action to be asked for again (its row says
    /// so, and is selected), or no longer.
    func setConfirming(_ action: String?) {
        guard var now = shown else { return }
        now.confirming = action
        shown = now
        if let action, let index = now.rows.firstIndex(where: { $0.id == action }) { selected = index }
        view?.update()
    }

    func close() {
        guard shown != nil else { return }
        shown = nil
        selected = 0
        if let view {
            self.view = nil
            dismiss(view)
        }
        onClose()
    }

    /// What the filter's keys do; true if taken.
    func command(_ command: FieldCommand, isRepeat: Bool = false) -> Bool {
        let key: MenuKeyEffect.Key
        switch command {
        case .up: key = .up
        case .down: key = .down
        case .enter: key = .enter
        case .escape: key = .escape
        case .tab, .backtab: key = .tab
        case .backspace: return false
        }
        let rows = shown?.rows ?? []
        switch MenuKeyEffect.of(key, selected: selected, count: rows.count) {
        case .select(let index)?:
            select(index)
        case .run?:
            guard rows.indices.contains(selected) else { return true }
            // Held down, ↵ repeats: not a second press.
            if isRepeat && rows[selected].isDestructive { return true }
            onRun(rows[selected])
        case .close?:
            close()
        case .stay?, nil:
            break
        }
        return true
    }

    /// ⌘Y: runs the list's Quick Look, if it has one; true if it did.
    @discardableResult
    func quickLook() -> Bool {
        guard let action = shown?.rows.first(where: { $0.id == ActionsShown.quickLookId }) else { return false }
        onRun(action)
        return true
    }

    /// Typed in the filter: the core lists for it.
    func typed(_ text: String) {
        onFilter(text)
    }

    func select(_ index: Int) {
        guard let rows = shown?.rows, rows.indices.contains(index), index != selected else { return }
        selected = index
        view?.update()
    }

    /// A row clicked (not the second click of a double click on one that
    /// can't be undone).
    func clicked(_ index: Int, clickCount: Int = 1) {
        guard let rows = shown?.rows, rows.indices.contains(index) else { return }
        selected = index
        if rows[index].isDestructive && clickCount > 1 { return }
        onRun(rows[index])
    }

    private static func clamp(_ index: Int, _ count: Int) -> Int {
        count == 0 ? 0 : min(max(0, index), count - 1)
    }
}

/// The ⌘K panel's view: a shadow under a clipped, continuous-cornered box
/// of the menu's grey with its line, holding the title, the list and the
/// filter.
@MainActor
final class ActionPanelView: NSView {
    let model: ActionMenuModel
    /// Flipped like the panel, so its parts are laid out from the top: the
    /// title, the list, then the rule and the filter at the bottom.
    let box = FlippedView()
    private let title = InkLabel(font: Look.Font.caption, ink: Tokens.Launcher.Color.soft)
    /// The person's scroller style, as the result list's (the snapshots
    /// pin theirs).
    let scroller = PinnedScrollView(scrollerStyle: ResultScroller.scrollerStyle)
    let list: ActionListView
    let filter: KeyField
    private let rule = NSView()
    /// The shadow's layers, from shadow-launcher-menu (its ring, then its
    /// fall).
    private let ring = CALayer()
    private let fall = CALayer()

    init(model: ActionMenuModel) {
        self.model = model
        list = ActionListView(model: model)
        filter = KeyField.plain(font: Look.Font.body, placeholder: "Search for actions…", label: "Filter Actions")
        super.init(frame: .zero)
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        setAccessibilityElement(false)

        let shadows = Tokens.Launcher.Shadow.menu
        for (layer, shadow) in zip([ring, fall], shadows) {
            layer.cornerRadius = Look.menuRadius
            layer.cornerCurve = .continuous
            layer.backgroundColor = Tokens.Launcher.Color.menu.cgColor
            layer.shadowColor = shadow.color.cgColor
            layer.shadowOpacity = 1
            layer.shadowOffset = CGSize(width: shadow.x, height: -shadow.y)
            layer.shadowRadius = shadow.blur / 2
            if shadow.spread != 0 {
                // A ring: a spread with no blur, round the box's path.
                layer.shadowPath = nil
            }
            self.layer?.addSublayer(layer)
        }

        box.wantsLayer = true
        box.layer?.cornerRadius = Look.menuRadius
        box.layer?.cornerCurve = .continuous
        box.layer?.masksToBounds = true
        box.layer?.backgroundColor = Tokens.Launcher.Color.menu.cgColor
        box.layer?.borderWidth = Look.line
        box.layer?.borderColor = Tokens.Launcher.Color.line.cgColor
        addSubview(box)

        title.setAccessibilityElement(false)
        box.addSubview(title)

        scroller.drawsBackground = false
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.scrollerKnobStyle = .light
        scroller.documentView = list
        box.addSubview(scroller)

        rule.wantsLayer = true
        rule.layer?.backgroundColor = Tokens.Launcher.Color.line.cgColor
        box.addSubview(rule)

        filter.onCommand = { [weak self] command in
            let isRepeat = NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true
            return self?.model.command(command, isRepeat: isRepeat) ?? false
        }
        filter.onText = { [weak self] text, composing in
            if !composing { self?.model.typed(text) }
        }
        filter.setAccessibilityIdentifier(PanelControl.actionsFilter.identifier())
        box.addSubview(filter)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    /// What is typed in its filter now.
    var filterText: String { filter.stringValue }

    /// Its size for the list now.
    var size: CGSize {
        CGSize(width: Look.menuWidth, height: ActionPanelLayout.height(model.entries))
    }

    /// Draws what the model holds now.
    func update() {
        title.text = model.shown?.title ?? ""
        list.update()
        setFrameSize(size)
        needsLayout = true
        layoutSubtreeIfNeeded()
        list.scrollToSelected()
    }

    override func layout() {
        super.layout()
        box.frame = bounds
        for layer in [ring, fall] {
            layer.frame = bounds
            layer.shadowPath = CGPath(
                roundedRect: bounds.insetBy(dx: -(Tokens.Launcher.Shadow.menu.first?.spread ?? 0) * (layer === ring ? 1 : 0),
                                            dy: -(Tokens.Launcher.Shadow.menu.first?.spread ?? 0) * (layer === ring ? 1 : 0)),
                cornerWidth: Look.menuRadius, cornerHeight: Look.menuRadius, transform: nil)
        }
        let inner = bounds.insetBy(dx: Look.line, dy: Look.line)
        let titleHeight = CGFloat(ActionPanelLayout.title)
        let lineHeight = Look.Font.caption.lineHeight
        title.frame = CGRect(
            x: inner.minX + Look.menuTitleSide, y: inner.minY + Look.menuTitleTop,
            width: inner.width - 2 * Look.menuTitleSide, height: lineHeight)
        let listHeight = CGFloat(ActionPanelLayout.list(model.entries))
        scroller.frame = CGRect(x: inner.minX, y: inner.minY + titleHeight, width: inner.width, height: listHeight)
        // As wide as the clip leaves it (a scroller that takes room takes it
        // from the list, as the page's does).
        scroller.tile()
        list.frame = CGRect(
            x: 0, y: 0, width: scroller.contentSize.width, height: CGFloat(ActionPanelLayout.content(model.entries)))
        let filterTop = scroller.frame.maxY
        rule.frame = CGRect(x: inner.minX, y: filterTop, width: inner.width, height: Look.line)
        let fieldHeight = ceil(filter.intrinsicContentSize.height)
        let band = Look.menuFilter - Look.line
        filter.frame = CGRect(
            x: inner.minX + Look.menuFilterSide, y: filterTop + Look.line + ((band - fieldHeight) / 2).rounded(),
            width: inner.width - 2 * Look.menuFilterSide, height: fieldHeight)
    }

    // Clicks inside it are its own, not the rows' under it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) ?? (frame.contains(point) ? self : nil)
    }
}

/// The list inside the ⌘K panel: its entries drawn in SwiftUI from the
/// CSS, and for VoiceOver a menu ("Actions for …") of menu items, the
/// selected one focused.
@MainActor
final class ActionListView: NSView {
    let model: ActionMenuModel
    private let host: NSHostingView<AnyView>
    private var items: [ActionItemElement] = []
    private var tracking: NSTrackingArea?
    private var lastMouse: NSPoint?

    init(model: ActionMenuModel) {
        self.model = model
        host = NSHostingView(rootView: AnyView(EmptyView()))
        super.init(frame: .zero)
        addSubview(host)
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        setAccessibilityIdentifier(PanelControl.actionsMenu.identifier())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    func update() {
        let entries = model.entries
        host.rootView = AnyView(
            ActionEntriesView(entries: entries, selected: model.selected, confirming: model.shown?.confirming)
                .panelLook())
        setAccessibilityLabel("Actions for \(model.shown?.title ?? "")")
        // One element for each action, "N more" and "No actions".
        var made: [ActionItemElement] = []
        var y = 0.0
        for entry in entries {
            let height = entry.height
            switch entry {
            case .action(let index, let action):
                let title = model.shown?.confirming == action.id ? ActionPanelEntry.confirmTitle(action) : action.title
                made.append(ActionItemElement(
                    list: self, label: title, shortcut: action.shortcut, index: index,
                    enabled: true, selected: index == model.selected, top: y, height: height))
            case .more(let words), .empty(let words):
                made.append(ActionItemElement(
                    list: self, label: words, shortcut: nil, index: nil, enabled: false, selected: false, top: y,
                    height: height))
            case .rule, .heading:
                break
            }
            y += height
        }
        items = made
        setAccessibilityChildren(made)
        if let focused = made.first(where: \.selected) {
            NSAccessibility.post(element: focused, notification: .focusedUIElementChanged)
        }
    }

    override func layout() {
        super.layout()
        host.frame = CGRect(x: Look.menuListSide, y: 0, width: bounds.width - 2 * Look.menuListSide, height: bounds.height)
    }

    /// Keeps the selected action in view, as scrollIntoView({ block: 'nearest' }).
    func scrollToSelected() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let top = ActionPanelLayout.scroll(
            toShow: model.selected, in: model.entries, top: clip.bounds.minY, height: clip.bounds.height)
        if top != clip.bounds.minY {
            clip.scroll(to: CGPoint(x: 0, y: top))
            enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    /// The action under a point, if any.
    func index(at point: NSPoint) -> Int? {
        var y = 0.0
        for entry in model.entries {
            if Double(point.y) >= y && Double(point.y) < y + entry.height {
                if case .action(let index, _) = entry { return index }
                return nil
            }
            y += entry.height
        }
        return nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    // Only a pointer that really moves selects: not a list scrolled under it.
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer { lastMouse = event.locationInWindow }
        guard let last = lastMouse, last != event.locationInWindow, let index = index(at: point) else { return }
        model.select(index)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        model.clicked(index, clickCount: event.clickCount)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
}

/// One of the menu's items for VoiceOver: its title, its key, whether it
/// can be chosen and whether it is the selected one; pressing it runs it.
final class ActionItemElement: NSAccessibilityElement {
    weak var list: ActionListView?
    let index: Int?
    let selected: Bool
    private let top: Double
    private let height: Double

    @MainActor
    init(list: ActionListView, label: String, shortcut: String?, index: Int?, enabled: Bool, selected: Bool,
         top: Double, height: Double) {
        self.list = list
        self.index = index
        self.selected = selected
        self.top = top
        self.height = height
        super.init()
        setAccessibilityParent(list)
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(label)
        setAccessibilityEnabled(enabled)
        setAccessibilitySelected(selected)
        if let shortcut { setAccessibilityHelp(KeyGlyphs.spoken([shortcut])) }
        setAccessibilityFrameInParentSpace(CGRect(x: 0, y: top, width: Double(Look.menuWidth), height: height))
    }

    override func accessibilityFrameInParentSpace() -> NSRect {
        CGRect(x: 0, y: top, width: Double(Look.menuWidth), height: height)
    }

    override func accessibilityFrame() -> NSRect {
        let list = self.list, top = self.top, height = self.height
        return MainActor.assumeIsolated {
            guard let list, let window = list.window else { return .zero }
            let local = CGRect(x: 0, y: top, width: list.bounds.width, height: height)
            return window.convertToScreen(list.convert(local, to: nil))
        }
    }

    override func accessibilityPerformPress() -> Bool {
        let list = self.list, index = self.index
        return MainActor.assumeIsolated {
            guard let index, let list else { return false }
            list.model.clicked(index)
            return true
        }
    }
}

/// The list's entries as ActionPanel.tsx draws them.
struct ActionEntriesView: View {
    let entries: [ActionPanelEntry]
    let selected: Int
    let confirming: String?
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                row(entry).frame(height: CGFloat(entry.height))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func row(_ entry: ActionPanelEntry) -> some View {
        switch entry {
        case .rule:
            // mt-1 border-t pt-1, across the list's padding.
            Rectangle().fill(ink.line).frame(height: Look.line)
                .padding(.horizontal, -Look.menuListSide)
                .frame(maxHeight: .infinity)
        case .heading(let text):
            Text(text)
                .launcherText(Look.Font.caption, ink.soft)
                .padding(.horizontal, Look.menuHeadingSide)
                .padding(.top, Look.menuHeadingTop)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .action(let index, let action):
            let paint = action.isDestructive ? ink.danger : ink.ink
            HStack(spacing: Look.menuRowGap) {
                ActionGlyph(id: action.id, color: paint)
                    .frame(width: Look.menuGlyph, height: Look.menuGlyph)
                Text(confirming == action.id ? ActionPanelEntry.confirmTitle(action) : action.title)
                    .launcherText(Look.Font.row, paint)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let shortcut = action.shortcut {
                    Text(shortcut).launcherText(Look.Font.small, ink.soft).fixedSize()
                }
            }
            .padding(.horizontal, Look.menuRowSide)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if index == selected {
                    RoundedRectangle(cornerRadius: Look.menuRowRadius, style: .continuous).fill(ink.active)
                }
            }
        case .more(let words), .empty(let words):
            Text(words)
                .launcherText(Look.Font.small, ink.soft)
                .padding(.horizontal, Look.menuNoteSide)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
/// A line of text in one of the launcher's fonts and inks, drawn by the
/// view itself, truncated at its end. (A text field's label draws a
/// see-through ink about twice as strong as it is.)
final class InkLabel: NSView {
    let font: LauncherFont
    let ink: TokenColor
    var text = "" { didSet { if text != oldValue { needsDisplay = true } } }

    init(font: LauncherFont, ink: TokenColor) {
        self.font = font
        self.ink = ink
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let face = font.nsFont
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        // Half the line's leading over the text, as a CSS line box has it.
        let leading = (bounds.height - (face.ascender - face.descender)) / 2
        NSAttributedString(string: text, attributes: [
            .font: face, .foregroundColor: ink.nsColor, .paragraphStyle: style,
        ]).draw(with: bounds.offsetBy(dx: 0, dy: leading), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
#endif
