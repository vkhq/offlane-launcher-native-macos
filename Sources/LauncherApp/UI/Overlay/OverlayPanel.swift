#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// An overlay's window (overlayWindow.ts): a borderless panel that never
/// makes the launcher the active app, above other windows on every Space
/// and over full-screen apps. A note's or a list's is on the HUD material,
/// dark, with the launcher's tint over it and the window's round corner; an
/// outline's and a grid's are clear, so what is under them shows. A lock's
/// is on the material too, square and without a shadow, as large as its
/// display and above the menu bar and the Dock. Only a grid's takes the
/// keys, and says when it loses them.
@MainActor
final class OverlayPanel: NSPanel, OverlayWindow {
    let kind: OverlayRules.Kind
    private let lostKeys: @MainActor () -> Void
    private let model = OverlayModel()
    /// Asked to show, and not since to hide.
    private var wanted = false

    init(kind: OverlayRules.Kind, lostKeys: @escaping @MainActor () -> Void) {
        self.kind = kind
        self.lostKeys = lostKeys
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = kind == .lock ? .screenSaver : .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = kind == .material
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .none

        let host = NSHostingView(rootView: OverlayRoot(model: model).panelLook())
        host.autoresizingMask = [.width, .height]
        if kind == .material || kind == .lock {
            let material = NSVisualEffectView()
            material.material = .hudWindow
            material.blendingMode = .behindWindow
            material.state = .active
            material.appearance = NSAppearance(named: .darkAqua)
            material.wantsLayer = true
            material.layer?.cornerRadius = kind == .lock ? 0 : Look.overlayWindowRadius
            material.layer?.cornerCurve = .continuous
            material.layer?.masksToBounds = true
            host.frame = material.bounds
            material.addSubview(host)
            contentView = material
        } else {
            contentView = host
        }
    }

    override var canBecomeKey: Bool { kind == .grid }
    override var canBecomeMain: Bool { false }

    // MARK: OverlayWindow

    func setBounds(_ bounds: OverlayRules.Rect) {
        setFrame(OverlayScreen.appKit(bounds), display: true)
    }

    func setClickThrough(_ on: Bool) { ignoresMouseEvents = on }

    func send(_ view: Contract.OverlayView?) { model.view = view }

    var onPress: ((String?) -> Void)? {
        get { model.onPress }
        set { model.onPress = newValue }
    }

    var onInput: ((Contract.GridInput) -> Void)? {
        get { model.onInput }
        set { model.onInput = newValue }
    }

    func show() {
        wanted = true
        if kind == .grid {
            // The keys, without making the launcher the active app's
            // windows come forward.
            makeKeyAndOrderFront(nil)
        } else {
            orderFrontRegardless()
        }
        if case .hud(let hud) = model.view?.content {
            // Said once, as it shows (role="status" aria-live="polite").
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: [hud.title, hud.detail].compactMap { $0 }.joined(separator: ", ")])
        }
    }

    func hide() {
        wanted = false
        orderOut(nil)
    }

    func destroy() {
        wanted = false
        orderOut(nil)
        close()
    }

    override func resignKey() {
        super.resignKey()
        if wanted, kind == .grid { lostKeys() }
    }

    // MARK: A grid's keys

    override func keyDown(with event: NSEvent) {
        guard kind == .grid, let name = Self.keyName(event.keyCode),
              let input = OverlayRules.gridKey(name, shift: event.modifierFlags.contains(.shift))
        else { return super.keyDown(with: event) }
        model.onInput?(input)
    }

    override func cancelOperation(_ sender: Any?) {
        if kind == .grid { model.onInput?(Contract.GridInput(key: "escape")) }
    }

    static func keyName(_ code: UInt16) -> String? {
        switch code {
        case 123: "ArrowLeft"
        case 124: "ArrowRight"
        case 125: "ArrowDown"
        case 126: "ArrowUp"
        case 36, 76: "Enter"
        case 53: "Escape"
        default: nil
        }
    }
}

/// The core's screen points (from the main display's top left, y down) and
/// AppKit's (from its bottom left, y up).
@MainActor
enum OverlayScreen {
    static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func appKit(_ rect: OverlayRules.Rect) -> CGRect {
        CGRect(x: rect.x, y: mainHeight - rect.y - rect.height, width: rect.width, height: rect.height)
    }

    static func core(_ rect: CGRect) -> OverlayRules.Rect {
        OverlayRules.Rect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static var pointer: OverlayRules.Point {
        let at = NSEvent.mouseLocation
        return OverlayRules.Point(x: at.x, y: mainHeight - at.y)
    }

    /// The whole of every display, the one with the pointer first.
    static var displays: [OverlayRules.Rect] {
        let at = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let first = screens.firstIndex { NSPointInRect(at, $0.frame) } ?? 0
        let ordered = screens.indices.contains(first) ? [screens[first]] + screens.enumerated().filter { $0.offset != first }.map(\.element) : screens
        return ordered.map { core($0.frame) }
    }

    /// The work area of the display a point is on, or of the nearest.
    static func workArea(_ point: OverlayRules.Point) -> OverlayRules.Rect {
        let at = CGPoint(x: point.x, y: mainHeight - point.y)
        let screens = NSScreen.screens
        let screen = screens.first { NSPointInRect(at, $0.frame) }
            ?? screens.min { distance($0.frame, at) < distance($1.frame, at) }
        return core(screen?.visibleFrame ?? .zero)
    }

    private static func distance(_ frame: CGRect, _ point: CGPoint) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }
}

/// What an overlay's window draws, and where its presses and input go.
@MainActor
final class OverlayModel: ObservableObject {
    @Published var view: Contract.OverlayView?
    var onPress: ((String?) -> Void)?
    var onInput: ((Contract.GridInput) -> Void)?
}

struct OverlayRoot: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        if let view = model.view {
            OverlayBody(view: view, press: Self.pressing(view, model), input: { model.onInput?($0) })
        }
    }

    /// Where it takes clicks, what a press says; nil where it doesn't (it
    /// lets clicks through, or is a grid, which says input instead).
    static func pressing(_ view: Contract.OverlayView, _ model: OverlayModel) -> ((String?) -> Void)? {
        if view.clickThrough { return nil }
        if case .grid = view.content { return nil }
        return { model.onPress?($0) }
    }
}
#endif
