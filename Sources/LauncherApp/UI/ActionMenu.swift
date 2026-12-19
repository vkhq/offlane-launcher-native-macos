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
/// keys stay in the filter: ↑ ↓ stop at the ends, ↵ runs, Esc (or ⌘K)
/// closes it; a row that holds a menu of its own ("Open With") opens it
/// beside the panel with → or ↵, and ← or Esc closes that. Typing asks
/// the core for the actions it finds and selects the first whose name
/// begins with what is typed. VoiceOver has a menu and its items.
/// An action that can't be undone is asked about first, once, in a
/// question over the panel (`AskDialogView`): its button does it, and
/// Cancel or Esc goes back to the menu on the same row. Any other action
/// the core asks for twice says so in its row ("Press ↵ Again to …"), and
/// ↵ again asks.
///
/// "Open" lasts from the core's list until the core's answer to the
/// chosen action, or until it closes.
@MainActor
@Observable
final class ActionMenuModel {
    private(set) var shown: ActionsShown?
    /// Where the menu is: the selected action's place among all the
    /// list's rows, whether that row's own menu is open beside the panel,
    /// and the row selected in there.
    private(set) var menu = ActionMenuState()
    /// The selected action's place among all the list's rows.
    var selected: Int { menu.selected }
    /// The actions of the menu open beside the panel; none while none is.
    var inside: [ActionsShown.Action] {
        guard menu.open, let rows = shown?.rows, rows.indices.contains(menu.selected) else { return [] }
        return rows[menu.selected].inside
    }
    /// An action was chosen (the core decides what it does, and whether it
    /// asks twice).
    @ObservationIgnored var onRun: (ActionsShown.Action) -> Void = { _ in }
    /// What is asked before an action is done to the item named by the
    /// menu's title; nil for one that runs at once.
    @ObservationIgnored var ask: (ActionsShown.Action, String) -> MenuAsk? = { MenuAsk.of($0, title: $1) }
    /// An action asked about first was said yes to.
    @ObservationIgnored var onRunAsked: (ActionsShown.Action, MenuAsk) -> Void = { _, _ in }
    /// Puts the question up over the panel with the keys in it, or takes
    /// it down (the launcher places it; tests keep it).
    @ObservationIgnored var presentAsk: (AskDialogView) -> Void = { _ in }
    @ObservationIgnored var dismissAsk: (AskDialogView) -> Void = { _ in }
    /// The action asked about, and what is asked, while the question is up.
    private(set) var asking: (action: ActionsShown.Action, ask: MenuAsk)?
    var isAsking: Bool { asking != nil }
    /// The question while it is up.
    @ObservationIgnored private(set) var dialog: AskDialogView?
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
        PanelPointer.still()
        shown = new
        menu = ActionMenuState(selected: Self.clamp(new.selected, new.rows.count))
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
        PanelPointer.still()
        var next = new
        if next.confirming == nil { next.confirming = old.confirming }
        shown = next
        menu = ActionMenuState(
            selected: MenuKeyEffect.typeSelect(next.rows.map(\.title), typed: view?.filterText ?? next.filter))
        view?.update()
    }

    /// The core waits for the action to be asked for again (its row says
    /// so, and is selected), or no longer.
    func setConfirming(_ action: String?) {
        guard var now = shown else { return }
        now.confirming = action
        shown = now
        if let action, let index = now.rows.firstIndex(where: { $0.id == action }) {
            menu = ActionMenuState(selected: index)
        }
        view?.update()
    }

    /// Runs `action`, or asks about it first where it asks.
    private func choose(_ action: ActionsShown.Action) {
        guard asking == nil else { return }
        guard let asked = ask(action, shown?.title ?? "") else { return onRun(action) }
        PanelPointer.still()
        asking = (action, asked)
        let dialog = AskDialogView(ask: asked)
        dialog.onAnswer = { [weak self] yes in self?.answer(yes) }
        self.dialog = dialog
        presentAsk(dialog)
        Speech.announce([asked.question, asked.detail].compactMap { $0 }.joined(separator: " "), priority: .high)
    }

    /// The question answered: it goes, the keys are back in the menu's
    /// filter on the same row, and a yes runs what was asked about.
    func answer(_ yes: Bool) {
        guard let asked = asking else { return }
        takeDownAsk()
        if let view, let window = view.window { window.makeFirstResponder(view.filter) }
        if yes { onRunAsked(asked.action, asked.ask) }
    }

    /// A key while the question is up: every one is its own.
    func askKey(_ key: AskRules.Key, isRepeat: Bool = false) {
        guard let dialog else { return }
        switch AskRules.key(key, isRepeat: isRepeat, focused: dialog.focused) {
        case .answer(let button): answer(button == .confirm)
        case .focus(let button): dialog.focus(button)
        case .nothing: break
        }
    }

    private func takeDownAsk() {
        asking = nil
        if let dialog {
            self.dialog = nil
            dismissAsk(dialog)
        }
    }

    func close() {
        guard shown != nil else { return }
        takeDownAsk()
        shown = nil
        menu = ActionMenuState()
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
        return press(key, isRepeat: isRepeat) ?? true
    }

    /// → or ← with nothing held: opens the selected row's own menu, or
    /// closes it; false where the key is the filter's own (its caret).
    func sideways(right: Bool) -> Bool {
        press(right ? .right : .left) ?? false
    }

    /// One of the menu's keys; nil where the menu has nothing for it.
    private func press(_ key: MenuKeyEffect.Key, isRepeat: Bool = false) -> Bool? {
        // The question has the keys while it is up.
        if asking != nil { return true }
        guard let rows = shown?.rows else { return nil }
        let wasOpen = !inside.isEmpty
        switch MenuKeyEffect.of(key, state: menu, rows: rows) {
        case .step(let next, let run)?:
            if next != menu {
                PanelPointer.still()
                menu = next
                view?.update()
            }
            // Held down, ↵ repeats: not a second press of one that can't
            // be undone, nor of one in a row's own menu.
            if let run, !(isRepeat && (run.isDestructive || wasOpen)) { choose(run) }
            return true
        case .close?:
            close()
            return true
        case .stay?:
            return true
        case nil:
            return nil
        }
    }

    /// ⌘Y: runs the list's Quick Look, if it has one; true if it did.
    @discardableResult
    func quickLook() -> Bool {
        guard asking == nil, let action = shown?.rows.first(where: { $0.id == ActionsShown.quickLookId }) else {
            return false
        }
        onRun(action)
        return true
    }

    /// Typed in the filter: the core lists for it.
    func typed(_ text: String) {
        onFilter(text)
    }

    /// The pointer moved onto a row: it is selected, unless a row's own
    /// menu is open beside the panel.
    func select(_ index: Int) {
        guard asking == nil, inside.isEmpty, let rows = shown?.rows, rows.indices.contains(index), index != selected
        else { return }
        menu = ActionMenuState(selected: index)
        view?.update()
    }

    /// A row clicked (not the second click of a double click on one that
    /// can't be undone); one that holds a menu opens it, or closes it.
    func clicked(_ index: Int, clickCount: Int = 1) {
        guard asking == nil, let rows = shown?.rows, rows.indices.contains(index) else { return }
        if rows[index].holds {
            menu = ActionMenuState(selected: index, open: !(menu.open && index == menu.selected))
            view?.update()
            return
        }
        menu = ActionMenuState(selected: index)
        view?.update()
        if rows[index].isDestructive && clickCount > 1 { return }
        choose(rows[index])
    }

    /// The pointer moved onto a row of the menu beside the panel.
    func selectInside(_ index: Int) {
        guard asking == nil, inside.indices.contains(index), index != menu.sub else { return }
        menu.sub = index
        view?.update()
    }

    /// A row of the menu beside the panel clicked.
    func clickedInside(_ index: Int) {
        let rows = inside
        guard asking == nil, rows.indices.contains(index) else { return }
        menu.sub = index
        choose(rows[index])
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
    /// The selected row's own menu, beside the panel at its left while it
    /// is open (a box of the panel's own kind).
    let submenu: ActionSubmenuView

    init(model: ActionMenuModel) {
        self.model = model
        submenu = ActionSubmenuView(model: model)
        list = ActionListView(model: model)
        filter = KeyField.plain(font: Look.Font.body, placeholder: "Search for actions…", label: "Filter Actions")
        super.init(frame: .zero)
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        setAccessibilityElement(false)

        MenuBox.dress(self, box: box, ring: ring, fall: fall)
        submenu.isHidden = true
        addSubview(submenu)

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
        submenu.update()
        needsLayout = true
        layoutSubtreeIfNeeded()
        list.scrollToSelected()
        submenu.scrollToSelected()
    }

    override func layout() {
        super.layout()
        box.frame = bounds
        MenuBox.layout(bounds, ring: ring, fall: fall)
        // flex items-end gap-1: beside the panel at its left, their
        // bottoms level.
        let beside = submenu.size
        submenu.frame = CGRect(
            x: -(Look.menuSubGap + beside.width), y: bounds.height - beside.height, width: beside.width,
            height: beside.height)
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
        // The input's box under its line (its cell centres its text in it).
        filter.frame = CGRect(
            x: inner.minX + Look.menuFilterSide, y: filterTop + Look.line,
            width: inner.width - 2 * Look.menuFilterSide, height: Look.menuFilter - Look.line)
    }

    // Clicks inside it are its own, not the rows' under it; the menu
    // beside it is outside its frame, and takes its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if !submenu.isHidden {
            let mine = superview.map { convert(point, from: $0) } ?? point
            if submenu.frame.contains(mine) { return submenu.hitTest(mine) ?? submenu }
        }
        return super.hitTest(point) ?? (frame.contains(point) ? self : nil)
    }
}

/// The ⌘K panel's box (ActionPanel.tsx's MENU_BOX): the menu's grey with
/// its line and a continuous corner, clipped, over the menu shadow's two
/// layers (its ring, then its fall).
@MainActor
enum MenuBox {
    static func dress(_ view: NSView, box: NSView, ring: CALayer, fall: CALayer) {
        view.wantsLayer = true
        let shadows = Tokens.Launcher.Shadow.menu
        for (layer, shadow) in zip([ring, fall], shadows) {
            layer.cornerRadius = Look.menuRadius
            layer.cornerCurve = .continuous
            layer.backgroundColor = Tokens.Launcher.Color.menu.cgColor
            layer.shadowColor = shadow.color.cgColor
            layer.shadowOpacity = 1
            layer.shadowOffset = CGSize(width: shadow.x, height: -shadow.y)
            layer.shadowRadius = shadow.blur / 2
            view.layer?.addSublayer(layer)
        }
        box.wantsLayer = true
        box.layer?.cornerRadius = Look.menuRadius
        box.layer?.cornerCurve = .continuous
        box.layer?.masksToBounds = true
        box.layer?.backgroundColor = Tokens.Launcher.Color.menu.cgColor
        box.layer?.borderWidth = Look.line
        box.layer?.borderColor = Tokens.Launcher.Color.line.cgColor
        view.addSubview(box)
    }

    static func layout(_ bounds: CGRect, ring: CALayer, fall: CALayer) {
        let spread = Tokens.Launcher.Shadow.menu.first?.spread ?? 0
        for layer in [ring, fall] {
            layer.frame = bounds
            // The ring: a spread with no blur, round the box's path.
            let out = layer === ring ? spread : 0
            layer.shadowPath = CGPath(
                roundedRect: bounds.insetBy(dx: -out, dy: -out),
                cornerWidth: Look.menuRadius, cornerHeight: Look.menuRadius, transform: nil)
        }
    }
}

/// The menu of actions a row of ⌘K holds ("Open With"), open beside the
/// panel: its rows, each with its picture, in a box of the panel's own
/// kind; p-1.5, at most the list's height, then it scrolls. A menu named
/// by its row to VoiceOver, its rows its items.
@MainActor
final class ActionSubmenuView: NSView {
    let model: ActionMenuModel
    let box = FlippedView()
    let scroller = PinnedScrollView(scrollerStyle: ResultScroller.scrollerStyle)
    private let host: NSHostingView<AnyView>
    private let ring = CALayer()
    private let fall = CALayer()

    init(model: ActionMenuModel) {
        self.model = model
        host = NSHostingView(rootView: AnyView(EmptyView()))
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        MenuBox.dress(self, box: box, ring: ring, fall: fall)
        host.sizingOptions = []
        scroller.drawsBackground = false
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.scrollerKnobStyle = .light
        scroller.documentView = host
        box.addSubview(scroller)
        setAccessibilityIdentifier(PanelControl.actionsSubmenu.identifier())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    /// Its size for the menu open now.
    var size: CGSize {
        CGSize(width: Look.menuWidth, height: ActionSubmenuLayout.height(model.inside.count))
    }

    func update() {
        let rows = model.inside
        isHidden = rows.isEmpty
        let menu = model
        let title = menu.shown.flatMap { $0.rows.indices.contains(menu.selected) ? $0.rows[menu.selected].title : nil }
        host.rootView = AnyView(
            ActionSubmenuRows(
                title: title ?? "", actions: rows, selected: menu.menu.sub,
                onPoint: { menu.selectInside($0) }, onClick: { menu.clickedInside($0) })
                .panelLook())
        needsLayout = true
    }

    override func layout() {
        super.layout()
        box.frame = bounds
        MenuBox.layout(bounds, ring: ring, fall: fall)
        scroller.frame = bounds.insetBy(dx: Look.line, dy: Look.line)
        scroller.tile()
        host.frame = CGRect(
            x: 0, y: 0, width: scroller.contentSize.width,
            height: CGFloat(ActionSubmenuLayout.content(model.inside.count)))
    }

    /// Keeps the selected row in view.
    func scrollToSelected() {
        guard !isHidden else { return }
        let clip = scroller.contentView
        let top = ActionSubmenuLayout.scroll(
            toShow: model.menu.sub, top: clip.bounds.minY, height: clip.bounds.height)
        if top != clip.bounds.minY {
            clip.scroll(to: CGPoint(x: 0, y: top))
            scroller.reflectScrolledClipView(clip)
        }
    }
}

/// The rows of the menu beside the panel, as ActionPanel.tsx draws them:
/// MENU_ROW, the selected one on the active white.
struct ActionSubmenuRows: View {
    let title: String
    let actions: [ActionsShown.Action]
    let selected: Int
    let onPoint: (Int) -> Void
    let onClick: (Int) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                HStack(spacing: Look.menuRowGap) {
                    ActionIcon(action: action, color: ink.ink)
                    Text(action.title)
                        .launcherText(Look.Font.row, ink.ink)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Look.menuRowSide)
                .frame(maxWidth: .infinity, minHeight: Look.menuRow, maxHeight: Look.menuRow)
                .background {
                    if index == selected {
                        RoundedRectangle(cornerRadius: Look.menuRowRadius, style: .continuous).fill(ink.active)
                    }
                }
                .contentShape(Rectangle())
                // Only a pointer that really moves selects (`PanelPointer`).
                .onContinuousHover { phase in
                    if case .active = phase, PanelPointer.moved() { onPoint(index) }
                }
                .onTapGesture { onClick(index) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(action.title)
                .accessibilityAddTraits(index == selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { onClick(index) }
            }
        }
        .padding(Look.menuListSide)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// An action's picture (ActionPanel.tsx's ActionIcon): a tool's own for
/// one that opens in a tool, else the glyph of what it does.
struct ActionIcon: View {
    let action: ActionsShown.Action
    let color: Color

    var body: some View {
        let inTool = action.id == "open-in-tool" || action.id == "quick-run"
        if inTool, let tool = action.toolId, let name = ArtStore.shared?.toolIcons[tool] {
            // size={18} -m-px: the tool's own line icon, a point out of the
            // glyph's box all round, its line the glyphs' at that size.
            LineIcon(
                name: name, size: Look.menuToolIcon,
                lineWidth: LineIcon.gridWidth(
                    forStroke: CGFloat(ArtStore.shared?.glyphs.lineWidth ?? 0), size: Look.menuToolIcon),
                paint: color)
                .frame(width: Look.menuGlyph, height: Look.menuGlyph)
        } else {
            ActionGlyph(id: action.id, color: color)
                .frame(width: Look.menuGlyph, height: Look.menuGlyph)
        }
    }
}

/// The mark on a row that holds a menu (ActionPanel.tsx's SubmenuMark): a
/// chevron on the glyphs' grid, soft.
struct SubmenuMark: View {
    let color: Color

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 6, y: 3.5))
            path.addLine(to: CGPoint(x: 10.5, y: 8))
            path.addLine(to: CGPoint(x: 6, y: 12.5))
        }
        .stroke(color, style: StrokeStyle(lineWidth: ArtStore.shared?.glyphs.lineWidth ?? 1.5, lineCap: .round, lineJoin: .round))
        .frame(width: Look.menuGlyph, height: Look.menuGlyph)
        .accessibilityHidden(true)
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
                ActionIcon(action: action, color: paint)
                Text(confirming == action.id ? ActionPanelEntry.confirmTitle(action) : action.title)
                    .launcherText(Look.Font.row, paint)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if action.holds { SubmenuMark(color: ink.soft) }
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
