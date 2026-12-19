#if canImport(AppKit)
import AppKit
import LauncherKit
import QuartzCore

/// A question asked once before something that can't be undone, over the
/// panel, as the Electron launcher's ConfirmDialog draws it: the panel
/// under the launcher's tint, and in its middle a box of the ⌘K panel's
/// kind (320 wide, a continuous 12 pt corner, a line and the menu shadow,
/// 16 pt inside) with what is asked, a line under it where there is one,
/// and at its right Cancel and the button that does it. Cancel has the
/// keys as it opens; ⇥ moves between the two buttons only; ↵ or Space
/// presses the one with the keys; Esc cancels. A press outside the box is
/// no answer and reaches nothing under it. VoiceOver has an alert dialog
/// named by the question and described by the line under it.
@MainActor
final class AskDialogView: NSView {
    let ask: MenuAsk
    let card: AskCardView
    /// Answered: true for the button that does it.
    var onAnswer: (Bool) -> Void = { _ in }
    /// The button with the keys.
    private(set) var focused = AskRules.first
    /// How much the panel's content is scaled (another interface size):
    /// its bounds stay in the panel's own points.
    var scale: CGFloat = 1

    init(ask: MenuAsk) {
        self.ask = ask
        let ink = PanelInk.current
        card = AskCardView(ask: ask, ink: ink)
        super.init(frame: .zero)
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        layer?.backgroundColor = ink.tintToken.cgColor
        layer?.cornerRadius = Look.panelRadius
        layer?.cornerCurve = .continuous
        setAccessibilityElement(false)
        addSubview(card)
        card.cancel.onPress = { [weak self] in self?.onAnswer(false) }
        card.confirm.onPress = { [weak self] in self?.onAnswer(true) }
        card.cancel.onFocus = { [weak self] in self?.took(.cancel) }
        card.confirm.onFocus = { [weak self] in self?.took(.confirm) }
        took(focused)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    /// Its bounds in the panel's own points, whatever its frame is scaled to.
    private func fitBounds() {
        guard scale != 1, scale > 0 else { return }
        let size = CGSize(width: frame.width / scale, height: frame.height / scale)
        if bounds.size != size { setBoundsSize(size) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitBounds()
        needsLayout = true
    }

    override func layout() {
        fitBounds()
        super.layout()
        let size = card.size
        card.frame = CGRect(
            x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
            width: size.width, height: size.height)
    }

    /// Gives `button` the keys.
    func focus(_ button: AskRules.Button) {
        took(button)
        let view = card.button(button)
        if let window, window.firstResponder !== view { window.makeFirstResponder(view) }
    }

    /// `button` has the keys: it is drawn so.
    private func took(_ button: AskRules.Button) {
        focused = button
        card.cancel.focused = button == .cancel
        card.confirm.focused = button == .confirm
    }

    /// The box fades in (animate-fade-in), unless motion is reduced.
    func appear() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        card.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Look.askFadeIn
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            card.animator().alphaValue = 1
        }
    }

    // A press anywhere over the panel is the question's own: its buttons',
    // or nobody's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let hit = super.hitTest(point)
        return hit is AskButton ? hit : self
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}

/// The question's box: an alert dialog to VoiceOver, named by what is
/// asked and described by the line under it.
@MainActor
final class AskCardView: NSView {
    let box = FlippedView()
    let question: InkLines
    let detail: InkLines?
    let cancel: AskButton
    let confirm: AskButton
    private let ring = CALayer()
    private let fall = CALayer()

    init(ask: MenuAsk, ink: PanelInk) {
        question = InkLines(text: ask.question, font: Look.Font.bodyMedium, ink: ink.token("ink"))
        detail = ask.detail.map { InkLines(text: $0, font: Look.Font.small, ink: ink.token("soft")) }
        cancel = AskButton(title: MenuAsk.cancel, color: ink.token("ink"), ink: ink, index: 0)
        confirm = AskButton(title: ask.confirm, color: ink.token("danger"), ink: ink, index: 1)
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        MenuBox.dress(self, box: box, ring: ring, fall: fall)
        box.addSubview(question)
        if let detail { box.addSubview(detail) }
        box.addSubview(cancel)
        box.addSubview(confirm)
        cancel.nextKeyView = confirm
        confirm.nextKeyView = cancel

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilitySubrole(NSAccessibility.Subrole(rawValue: "AXApplicationAlertDialog"))
        setAccessibilityRoleDescription("alert dialog")
        setAccessibilityLabel(ask.question)
        if let words = ask.detail { setAccessibilityHelp(words) }
        setAccessibilityModal(true)
        setAccessibilityIdentifier(PanelControl.ask.identifier())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    func button(_ which: AskRules.Button) -> AskButton {
        which == .cancel ? cancel : confirm
    }

    /// How wide its text is: the box less its line and its padding.
    private var textWidth: CGFloat { Look.askWidth - 2 * Look.line - 2 * Look.askPad }

    /// Its size for what it asks.
    var size: CGSize {
        var height = 2 * Look.line + 2 * Look.askPad + question.height(for: textWidth)
        if let detail { height += Look.askTextGap + detail.height(for: textWidth) }
        height += Look.askGap + Look.askButton
        return CGSize(width: Look.askWidth, height: height)
    }

    override func layout() {
        super.layout()
        box.frame = bounds
        MenuBox.layout(bounds, ring: ring, fall: fall)
        let left = Look.line + Look.askPad
        var y = Look.line + Look.askPad
        let asked = question.height(for: textWidth)
        question.frame = CGRect(x: left, y: y, width: textWidth, height: asked)
        y += asked
        if let detail {
            y += Look.askTextGap
            let under = detail.height(for: textWidth)
            detail.frame = CGRect(x: left, y: y, width: textWidth, height: under)
            y += under
        }
        y += Look.askGap
        // justify-end gap-2: Cancel, then the button that does it, at the
        // right; a long name is cut rather than pushing Cancel out.
        let right = left + textWidth
        let cancelWidth = cancel.width
        let confirmWidth = min(confirm.width, textWidth - cancelWidth - Look.askButtonGap)
        confirm.frame = CGRect(x: right - confirmWidth, y: y, width: confirmWidth, height: Look.askButton)
        cancel.frame = CGRect(
            x: confirm.frame.minX - Look.askButtonGap - cancelWidth, y: y, width: cancelWidth, height: Look.askButton)
    }
}

/// One of the question's buttons, as the launcher's other buttons are
/// (ConfirmDialog.tsx's BUTTON): as tall as a card's button with its
/// continuous corner, a line round it, on the bar's grey, its name small
/// and medium; under the pointer or with the keys on the line's grey, and
/// with the keys its line the strong focus white. A button to VoiceOver;
/// it takes the keys, and only a click of its own.
@MainActor
final class AskButton: NSView {
    let title: String
    var onPress: () -> Void = {}
    /// It took the keys.
    var onFocus: () -> Void = {}
    /// Whether it has the keys.
    var focused = false { didSet { if focused != oldValue { dress() } } }
    private var hovered = false { didSet { if hovered != oldValue { dress() } } }
    private let ink: PanelInk
    private let label: InkLabel
    /// Whether the run of clicks being made began on it.
    private var began = false
    private var tracking: NSTrackingArea?

    init(title: String, color: TokenColor, ink: PanelInk, index: Int) {
        self.title = title
        self.ink = ink
        label = InkLabel(font: Look.Font.smallMedium, ink: color)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Look.askButtonRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = Look.line
        label.text = title
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityIdentifier(PanelControl.ask.identifier(index))
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    /// How wide it is for its name: px-2.5 inside its line.
    var width: CGFloat {
        let name = NSAttributedString(string: title, attributes: [.font: Look.Font.smallMedium.nsFont]).size().width
        return name.rounded(.up) + 2 * (Look.askButtonSide + Look.line)
    }

    private func dress() {
        layer?.backgroundColor = ink.token(focused || hovered ? "line" : "bar").cgColor
        layer?.borderColor = ink.token(focused ? "focusStrong" : "line").cgColor
    }

    override func layout() {
        super.layout()
        let line = Look.Font.smallMedium.lineHeight
        let side = Look.askButtonSide + Look.line
        label.frame = CGRect(
            x: side, y: ((bounds.height - line) / 2).rounded(), width: max(0, bounds.width - 2 * side), height: line)
    }

    // A press on its name is a press on it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        onFocus()
        NSAccessibility.post(element: self, notification: .focusedUIElementChanged)
        return true
    }

    override func isAccessibilityFocused() -> Bool { focused }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }

    /// A click on it counting `count`: its own, or the second of a double
    /// click that began elsewhere, which is no answer.
    func clicked(count: Int) {
        if AskRules.ownsClick(count: count, began: began) { onPress() }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount <= 1 { began = true }
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        clicked(count: event.clickCount)
    }

    // The panel takes the question's keys before they come here; one that
    // does come is not passed on (nor beeped at).
    override func keyDown(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
}

/// Lines of text in one of the launcher's fonts and inks, wrapped at its
/// width, each in a CSS line box of the font's line height; drawn by the
/// view itself (as `InkLabel`, for the same reason). Text to VoiceOver.
@MainActor
final class InkLines: NSView {
    let text: String
    let font: LauncherFont
    let ink: TokenColor

    init(text: String, font: LauncherFont, ink: TokenColor) {
        self.text = text
        self.font = font
        self.ink = ink
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    private var attributed: NSAttributedString {
        let face = font.nsFont
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.minimumLineHeight = font.lineHeight
        style.maximumLineHeight = font.lineHeight
        // Half the line's leading under the text too, as a CSS line box
        // centres it (the text system puts it all over the text).
        let leading = font.lineHeight - (face.ascender - face.descender)
        return NSAttributedString(string: text, attributes: [
            .font: face, .foregroundColor: ink.nsColor, .paragraphStyle: style, .baselineOffset: leading / 2,
        ])
    }

    /// How tall it is at `width`: its lines, each a line box.
    func height(for width: CGFloat) -> CGFloat {
        let tall = attributed.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]
        ).height
        return max(1, (tall / font.lineHeight).rounded()) * font.lineHeight
    }

    override func draw(_ dirtyRect: NSRect) {
        attributed.draw(with: bounds, options: [.usesLineFragmentOrigin])
    }
}
#endif
