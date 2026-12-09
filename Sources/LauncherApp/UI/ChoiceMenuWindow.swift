#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A choice's menu, as the Electron launcher's form/Menu.tsx opens one: a
/// small window of its own under what it opens from (so it can reach past
/// the panel), with the HUD material and the system's rounded corners and
/// shadow, as that window has them; a filter field on top that keeps the
/// keys, then the options, the chosen one marked. Typing narrows them (as
/// the launcher compares text), ↑ ↓ go round, ↵ takes one, Esc closes it
/// and nothing else. VoiceOver has a list box of options.
@MainActor
final class ChoiceMenuWindow: NSPanel {
    private(set) var choices: ChoiceMenu
    let label: String
    let filter: KeyField
    let list: ChoiceListView
    private let scroller = NSScrollView()
    private let rule = NSView()
    private let anchor: CGRect
    private let wide: Bool
    var onPick: (String) -> Void = { _ in }
    /// It closed; `back`: the keys go back to what it opened from.
    var onClose: (Bool) -> Void = { _ in }
    private var closed = false

    /// `anchor`: what it opens from, on the screen.
    init(options: [ChoiceMenu.Option], value: String?, label: String, anchor: CGRect, wide: Bool) {
        choices = ChoiceMenu(options: options, value: value)
        self.label = label
        self.anchor = anchor
        self.wide = wide
        filter = KeyField.plain(font: Look.Font.body, placeholder: "Search…", label: "Search \(label)")
        list = ChoiceListView()
        super.init(
            contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = LauncherPanel.behavior
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        appearance = NSAppearance(named: .darkAqua)

        let root = NSView()
        let material = NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.autoresizingMask = [.width, .height]
        root.addSubview(material)

        filter.setAccessibilitySubrole(.searchField)
        filter.setAccessibilityIdentifier(PanelControl.choiceFilter.identifier())
        filter.onCommand = { [weak self] command in self?.command(command) ?? false }
        filter.onText = { [weak self] text, composing in
            guard let self, !composing else { return }
            choices.type(text)
            relayout()
        }
        root.addSubview(filter)
        rule.wantsLayer = true
        rule.layer?.backgroundColor = Tokens.Launcher.Color.line.cgColor
        root.addSubview(rule)
        scroller.drawsBackground = false
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.scrollerStyle = .overlay
        scroller.scrollerKnobStyle = .light
        scroller.documentView = list
        root.addSubview(scroller)
        contentView = root
        material.frame = root.bounds

        list.menuWindow = self
        list.setAccessibilityLabel(label)
        relayout()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// ⌘Q does nothing over the panel, here too.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, LauncherPanel.panelKey(event) == .quit { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// Shows it over `parent`, the keys in its filter.
    func open(over parent: NSWindow) {
        parent.addChildWindow(self, ordered: .above)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(filter)
    }

    /// Lays it out and sizes it for what is shown now.
    func relayout() {
        let screen = (NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        // In a space with y down from the screen's top, as the page has it.
        let top = screen.maxY
        let placed = ChoiceMenu.frame(
            anchor: (Double(anchor.minX), Double(top - anchor.maxY), Double(anchor.width), Double(anchor.height)),
            wide: wide, wanted: choices.height, screenBottom: Double(top - screen.minY))
        let frame = CGRect(
            x: placed.x, y: Double(top) - placed.y - placed.height, width: placed.width, height: placed.height)
        setFrame(frame, display: false)
        let bounds = CGRect(origin: .zero, size: frame.size)
        let search = Look.choiceSearch
        // Not flipped: the filter at the top, its box over its line (its
        // cell centres its text in it).
        filter.frame = CGRect(
            x: Look.choiceFilterSide, y: bounds.maxY - (search - Look.line),
            width: bounds.width - 2 * Look.choiceFilterSide, height: search - Look.line)
        rule.frame = CGRect(x: 0, y: bounds.maxY - search, width: bounds.width, height: Look.line)
        scroller.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - search)
        list.show(choices, width: bounds.width)
        list.scrollToActive()
    }

    private func command(_ command: FieldCommand) -> Bool {
        switch command {
        case .up, .down:
            choices.move(command == .down ? 1 : -1)
            relayout()
        case .enter:
            if let chosen = choices.chosen { take(chosen.value) }
        case .escape:
            finish(back: true)
        case .tab, .backtab:
            break
        case .backspace:
            return false
        }
        return true
    }

    /// Takes an option: the core is told with the form.
    func take(_ value: String) {
        onPick(value)
        finish(back: true)
    }

    /// Activates the option at a place among those shown (the pointer).
    func activate(_ index: Int) {
        guard index != choices.active else { return }
        choices.activate(index)
        list.show(choices, width: frame.width)
    }

    func finish(back: Bool) {
        guard !closed else { return }
        closed = true
        parent?.removeChildWindow(self)
        orderOut(nil)
        onClose(back)
    }

    // Losing the keys to anything but its panel closes it, as a menu.
    override func resignKey() {
        super.resignKey()
        Task { @MainActor [weak self] in self?.finish(back: false) }
    }
}

/// The options: drawn in SwiftUI from Menu.tsx's classes, and for
/// VoiceOver a list box of options, the active one selected.
@MainActor
final class ChoiceListView: NSView {
    weak var menuWindow: ChoiceMenuWindow?
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var choices: ChoiceMenu?
    private var tracking: NSTrackingArea?
    private var lastMouse: NSPoint?

    init() {
        super.init(frame: .zero)
        addSubview(host)
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilitySubrole(.init(rawValue: "AXListBox"))
        setAccessibilityIdentifier(PanelControl.choiceMenu.identifier())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    func show(_ menu: ChoiceMenu, width: CGFloat) {
        choices = menu
        let shown = menu.shown
        let height = menu.rowTop(shown.count) + Double(shown.isEmpty ? Look.choiceNone : 0) + Double(Look.choicePadding)
        frame = CGRect(x: 0, y: 0, width: width, height: max(height, Double(enclosingScrollView?.contentSize.height ?? 0)))
        host.frame = bounds
        host.rootView = AnyView(ChoiceRowsView(menu: menu).panelLook())
        var options: [ChoiceOptionElement] = []
        for (index, option) in shown.enumerated() {
            options.append(ChoiceOptionElement(
                list: self, option: option, index: index, active: index == menu.active,
                top: menu.rowTop(index), height: Double(Look.choiceRow)))
        }
        setAccessibilityChildren(options)
        if let active = options.first(where: { $0.active }) {
            setAccessibilitySelectedChildren([active])
            NSAccessibility.post(element: active, notification: .focusedUIElementChanged)
        }
    }

    func scrollToActive() {
        guard let menu = choices, let clip = enclosingScrollView?.contentView else { return }
        let top = CGFloat(menu.rowTop(menu.active))
        let bottom = top + Look.choiceRow
        var y = clip.bounds.minY
        if top - Look.choicePadding < y { y = max(0, top - Look.choicePadding) }
        if bottom + Look.choicePadding > y + clip.bounds.height { y = bottom + Look.choicePadding - clip.bounds.height }
        if y != clip.bounds.minY {
            clip.scroll(to: CGPoint(x: 0, y: y))
            enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    func index(at point: NSPoint) -> Int? {
        guard let menu = choices else { return nil }
        for index in menu.shown.indices {
            let top = CGFloat(menu.rowTop(index))
            if point.y >= top && point.y < top + Look.choiceRow { return index }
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

    override func mouseMoved(with event: NSEvent) {
        defer { lastMouse = event.locationInWindow }
        guard let last = lastMouse, last != event.locationInWindow,
              let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        menuWindow?.activate(index)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let menu = choices, let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        menuWindow?.take(menu.shown[index].value)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
}

/// One option for VoiceOver; pressing it takes it.
final class ChoiceOptionElement: NSAccessibilityElement {
    weak var list: ChoiceListView?
    let value: String
    let active: Bool
    private let top: Double
    private let height: Double

    @MainActor
    init(list: ChoiceListView, option: ChoiceMenu.Option, index: Int, active: Bool, top: Double, height: Double) {
        self.list = list
        value = option.value
        self.active = active
        self.top = top
        self.height = height
        super.init()
        setAccessibilityParent(list)
        setAccessibilityRole(.staticText)
        setAccessibilitySubrole(.init(rawValue: "AXOption"))
        setAccessibilityLabel(option.note.map { "\(option.label), \($0)" } ?? option.label)
        setAccessibilitySelected(active)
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
        let list = self.list, value = self.value
        return MainActor.assumeIsolated {
            guard let list else { return false }
            list.menuWindow?.take(value)
            return true
        }
    }
}

/// The options as Menu.tsx draws them: p-2; each 36 pt, gap-2 px-2, the
/// body's size medium, its note soft at the right and a rule after it
/// (mx-1 my-2), the active one on the active white with a continuous
/// 10 pt corner; "No results" small and soft.
struct ChoiceRowsView: View {
    let menu: ChoiceMenu
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shown = menu.shown
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, option in
                HStack(spacing: Look.choiceRowGap) {
                    if let picture = option.picture { OptionPicture(picture: picture) }
                    Text(option.label)
                        .launcherText(Look.Font.row, ink.ink)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let note = option.note {
                        Text(note).launcherText(Look.Font.row, ink.soft).fixedSize()
                    }
                }
                .padding(.horizontal, Look.choiceRowSide)
                .frame(height: Look.choiceRow)
                .background {
                    if index == menu.active {
                        RoundedRectangle(cornerRadius: Look.choiceRowRadius, style: .continuous).fill(ink.active)
                    }
                }
                if menu.ruled(index) {
                    Rectangle().fill(ink.line).frame(height: Look.line)
                        .padding(.horizontal, Look.choiceRuleSide)
                        .padding(.vertical, Look.choiceRuleGap)
                }
            }
            if shown.isEmpty {
                Text("No results")
                    .launcherText(Look.Font.small, ink.soft)
                    .padding(.horizontal, Look.choiceRowSide)
                    .padding(.vertical, Look.choiceNoneTop)
            }
            Spacer(minLength: 0)
        }
        .padding(Look.choicePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
#endif
