#if canImport(AppKit)
import AppKit
import LauncherKit
import Quartz

/// The launcher's window: a panel without a frame that takes keys while another
/// app stays the active one, above other apps' windows (full-screen ones
/// included) on every Space, out of Mission Control and the window cycle.
/// Set up as the reference sets up its window: a panel, pop-up-menu level,
/// visible on all workspaces and over full screen, hidden in Mission Control.
final class LauncherPanel: NSPanel {
    /// The window behaviour the launcher needs, in one place for its tests.
    static let behavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
    ]

    /// Who rounds its corners (PanelFrame).
    let corners: PanelFrame.Corners

    /// The window's style for its corners: with the system's, a titled
    /// window whose title bar is hidden and whose content fills it, as the
    /// reference's frameless window is, so macOS rounds and shadows it.
    static func styleMask(for corners: PanelFrame.Corners) -> NSWindow.StyleMask {
        switch corners {
        case .system: [.titled, .fullSizeContentView, .nonactivatingPanel]
        case .radius: [.borderless, .nonactivatingPanel]
        }
    }

    /// Whether it casts the design's shadow (the fading picture doesn't).
    let castsShadow: Bool

    init(contentRect: NSRect, corners: PanelFrame.Corners = PanelFrame.corners, castsShadow: Bool = true) {
        self.corners = corners
        self.castsShadow = castsShadow
        super.init(
            contentRect: contentRect,
            styleMask: Self.styleMask(for: corners),
            backing: .buffered,
            defer: false
        )
        // Floating first: setting it puts the level back to .floating.
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = Self.behavior
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        // AppKit's own window animations are off: the panel's fade is its
        // own (PanelFade), so it can go at once and only its picture fade.
        animationBehavior = .none
        hasShadow = PanelFrame.hasShadow
        isOpaque = false
        backgroundColor = .clear
        tabbingMode = .disallowed
        // ⇥ reaches the bar's buttons (full keyboard access) as they come
        // and go.
        autorecalculatesKeyViewLoop = true
        // Dark, as the design is, whatever the person's appearance: the
        // menus and sheets it shows follow.
        appearance = NSAppearance(named: .darkAqua)
        if corners == .system {
            // No title and no buttons: only the rounding and the shadow.
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                standardWindowButton(button)?.isHidden = true
            }
        }
    }

    /// Sets what the panel shows: the system's popover material, masked to
    /// the panel's corners, with `content` over it.
    func setContent(_ content: NSView) {
        let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        let material = PanelMaterial.make(frame: root.bounds, corners: corners)
        root.addSubview(material)
        content.frame = root.bounds
        content.autoresizingMask = [.width, .height]
        root.addSubview(content)
        if case .radius(let radius) = corners {
            root.layer?.cornerRadius = radius
            root.layer?.cornerCurve = .circular
            root.layer?.masksToBounds = true
        }
        contentView = root
        self.material = material
        self.content = content
        if castsShadow, case .radius(let radius) = corners, !PanelFrame.hasShadow, shade == nil {
            shade = PanelShadowWindow(radius: radius)
        }
    }

    /// The design's shadow behind the panel, once its content is set.
    private(set) var shade: PanelShadowWindow?
    private var placingShade = false

    /// Puts the shadow where the panel is: behind it while it shows;
    /// gone while it doesn't. (Its alpha follows the panel's as that is
    /// set, and fades with it in `PanelFade`.)
    func placeShade() {
        guard let shade, !placingShade else { return }
        // Adding or taking away a child window may order this one again.
        placingShade = true
        defer { placingShade = false }
        if isVisible {
            shade.setFrame(PanelShadowWindow.frame(around: frame), display: false)
            shade.level = level
            if shade.parent !== self { addChildWindow(shade, ordered: .below) }
        } else {
            if shade.parent === self { removeChildWindow(shade) }
            shade.orderOut(nil)
        }
    }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWindowNumber: Int) {
        super.order(place, relativeTo: otherWindowNumber)
        placeShade()
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        placeShade()
    }

    override func orderFront(_ sender: Any?) {
        super.orderFront(sender)
        placeShade()
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        placeShade()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        placeShade()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        placeShade()
    }

    override var alphaValue: CGFloat {
        didSet { shade?.alphaValue = alphaValue }
    }

    /// What is drawn over the material, once set.
    private(set) var content: NSView?

    /// The material under the content, once set.
    private(set) var material: NSVisualEffectView?

    /// Borderless windows can't be key unless they say so; the panel takes
    /// the keys for its field.
    override var canBecomeKey: Bool { takesKeys }
    /// False for the picture that fades as the panel goes: it never takes
    /// the keys.
    var takesKeys = true
    /// Never main: the front app keeps its main window.
    override var canBecomeMain: Bool { false }

    /// The keys the panel itself answers (⌘W, ⌘⇧L, ⌘K); true if taken.
    var onKeyEquivalent: ((PanelKey) -> Bool)?
    /// Every other key going down, before whatever has the keys sees it;
    /// true if taken there.
    var onKeyDown: ((NSEvent) -> Bool)?
    /// ⌘ (or another modifier) went down or up.
    var onFlagsChanged: ((NSEvent) -> Void)?
    /// The left button went down, moved down or up, in the panel.
    var onMouse: ((NSEvent) -> Void)?
    /// Quick Look over the panel, which the panel controls while it has a
    /// file to show.
    weak var previews: Previews?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            if firstLook(event) { return }
        case .flagsChanged:
            onFlagsChanged?(event)
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            onMouse?(event)
        default:
            break
        }
        super.sendEvent(event)
    }

    /// A ⌘ key the panel's own keys looked at first (`performKeyEquivalent`,
    /// before the main menu) and didn't take: if the menu doesn't take it
    /// either it comes again through `sendEvent`, not to be looked at twice.
    private weak var lookedFirst: NSEvent?

    /// The panel's keys (⌘W, ⌘⇧L, ⌘K, then the launcher's: ⌘↵, ⌘1–⌘9, ⌘Z
    /// when it undoes the core's last action) before the main menu's Edit
    /// items and the field. True if taken.
    private func panelKeys(_ event: NSEvent) -> Bool {
        if let key = Self.panelKey(event), onKeyEquivalent?(key) == true { return true }
        return onKeyDown?(event) == true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            if panelKeys(event) { return true }
            lookedFirst = event
        }
        return super.performKeyEquivalent(with: event)
    }

    private func firstLook(_ event: NSEvent) -> Bool {
        if lookedFirst === event {
            lookedFirst = nil
            return false
        }
        return panelKeys(event)
    }

    // Quick Look asks the key window's responders for a controller: the
    // panel is, while it has a file to show.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        previews?.accepts ?? false
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previews?.begin(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previews?.end(panel)
    }

    /// A Close from a menu hides it as ⌘W does.
    override func performClose(_ sender: Any?) {
        if onKeyEquivalent?(.close) != true { super.performClose(sender) }
    }

    static func panelKey(_ event: NSEvent) -> PanelKey? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return PanelKey(
            key: event.charactersIgnoringModifiers ?? "", command: flags.contains(.command),
            shift: flags.contains(.shift), option: flags.contains(.option),
            control: flags.contains(.control), isRepeat: event.isARepeat
        )
    }

    private lazy var keyFieldEditor: KeyFieldEditor = {
        let editor = KeyFieldEditor()
        editor.isFieldEditor = true
        editor.useDesignCaret()
        return editor
    }()

    /// The search field gets the editor that reports composing text.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if object is KeyField { return keyFieldEditor }
        return super.fieldEditor(createFlag, for: object)
    }
}
#endif
