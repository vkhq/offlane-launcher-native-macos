#if canImport(AppKit)
import AppKit
import LauncherKit

/// The launcher's window: a borderless panel that takes keys while another
/// app stays the active one, above other apps' windows (full-screen ones
/// included) on every Space, out of Mission Control and the window cycle.
/// Set up as the reference sets up its window: a panel, pop-up-menu level,
/// visible on all workspaces and over full screen, hidden in Mission Control.
final class LauncherPanel: NSPanel {
    /// The window behaviour the launcher needs, in one place for its tests.
    static let behavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
    ]

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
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
        // No motion: the panel appears and goes at once.
        animationBehavior = .none
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        // Dark even while the rest of macOS is light.
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Borderless windows can't be key unless they say so; the panel takes
    /// the keys for its field.
    override var canBecomeKey: Bool { true }
    /// Never main: the front app keeps its main window.
    override var canBecomeMain: Bool { false }

    /// The keys the panel itself answers (⌘W, ⌘⇧L); true if taken.
    var onKeyEquivalent: ((PanelKey) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let key = Self.panelKey(event), onKeyEquivalent?(key) == true { return }
        super.sendEvent(event)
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
        return editor
    }()

    /// The search field gets the editor that reports composing text.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if object is KeyField { return keyFieldEditor }
        return super.fieldEditor(createFlag, for: object)
    }
}
#endif
