#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The Top-Edge Tray's window (edgeTrayWindow.ts): a borderless panel on
/// the HUD material, dark, with the launcher's tint over it and the
/// window's round corner and shadow, above other windows on every Space and
/// over full-screen apps, that never makes the launcher the active app.
/// Files let go of on it are handed to the core; a row drags out as its
/// file, opens on a double click, and has its menu on a right click. Once
/// clicked it has the keys: ↑↓ move, ↵ opens, ⌫ takes the row out and Esc
/// closes it.
@MainActor
final class EdgeTrayPanel: NSPanel, EdgeTrayWindow {
    let model = EdgeTrayModel()
    /// Where a row's drag began, for the core's drag-out to start from
    /// while the button is still down.
    private(set) var dragOrigin: (view: NSView, event: NSEvent)?
    /// Its menu is up.
    private var menuOpen = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .none

        let drop = EdgeTrayDropView(model: model)
        let host = NSHostingView(rootView: EdgeTrayBody(model: model).panelLook())
        host.autoresizingMask = [.width, .height]
        let material = NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.appearance = NSAppearance(named: .darkAqua)
        material.wantsLayer = true
        material.layer?.cornerRadius = Look.overlayWindowRadius
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        host.frame = material.bounds
        material.addSubview(host)
        drop.frame = material.bounds
        drop.autoresizingMask = [.width, .height]
        material.addSubview(drop)
        contentView = material
        model.onDragStart = { [weak self] id in self?.dragStart(id) }
        // Its menu is up: it stays open meanwhile.
        for (name, open) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isVisible else { return }
                    self.menuOpen = open
                }
            }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // MARK: EdgeTrayWindow

    func show(_ state: Contract.EdgeTrayState, at bounds: OverlayRules.Rect) {
        model.state = state
        model.selectedId = nil
        setFrame(OverlayScreen.appKit(bounds), display: true)
        orderFrontRegardless()
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: state.items.isEmpty ? EdgeTrayBody.empty : "Tray, \(EdgeTrayRules.count(state.items.count))"])
    }

    func update(_ state: Contract.EdgeTrayState) { model.state = state }

    func hide() {
        model.dropping = false
        orderOut(nil)
    }

    var isHeld: Bool {
        menuOpen || isKeyWindow || (dragOrigin != nil && NSEvent.pressedMouseButtons & 1 != 0)
    }

    // MARK: The keys, once clicked

    override func keyDown(with event: NSEvent) {
        guard let key = EdgeTrayRules.key(Self.keyName(event)) else { return super.keyDown(with: event) }
        model.key(key)
    }

    override func cancelOperation(_ sender: Any?) { model.key(.hide) }

    static func keyName(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 126: "ArrowUp"
        case 125: "ArrowDown"
        case 36, 76: "Enter"
        case 51: "Backspace"
        case 117: "Delete"
        case 53: "Escape"
        default: event.charactersIgnoringModifiers ?? ""
        }
    }

    // MARK: A row's drag

    /// A row is being dragged: the core asked to drag it out, which starts
    /// from here while the button is down.
    private func dragStart(_ id: String) {
        guard let event = currentEvent ?? NSApp.currentEvent, let view = contentView else { return }
        dragOrigin = (view, event)
        model.onAct("drag", [id])
    }

    /// The drag out ended, or never began.
    func dragEnded() { dragOrigin = nil }
}

/// What the tray draws, and where what is done on it goes.
@MainActor
final class EdgeTrayModel: ObservableObject {
    @Published var state = Contract.EdgeTrayState(items: [], full: false)
    @Published var selectedId: String?
    /// A drag carrying files is over it.
    @Published var dropping = false
    var onDrop: ([String]) -> Void = { _ in }
    var onAct: (Contract.EdgeTrayActParamsAction, [String]) -> Void = { _, _ in }
    var onRemove: ([String]) -> Void = { _ in }
    var onClear: () -> Void = {}
    var onHide: () -> Void = {}
    var onDragStart: (String) -> Void = { _ in }

    /// The row selected, or else the first, as long as there is one.
    var selected: Contract.EdgeTrayEntry? {
        state.items.first { $0.id == selectedId } ?? state.items.first
    }

    func key(_ key: EdgeTrayRules.Key) {
        if key == .hide { return onHide() }
        guard let selected, let at = state.items.firstIndex(of: selected) else { return }
        switch key {
        case .up: selectedId = state.items[max(at - 1, 0)].id
        case .down: selectedId = state.items[min(at + 1, state.items.count - 1)].id
        case .remove: onRemove([selected.id])
        case .open: onAct("open", [selected.id])
        case .hide: break
        }
    }
}

/// Takes files let go of on the tray, by their paths, and says while a
/// drag carrying files is over it. Clicks go through to the rows.
final class EdgeTrayDropView: NSView {
    private let model: EdgeTrayModel

    init(model: EdgeTrayModel) {
        self.model = model
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func paths(_ info: NSDraggingInfo) -> [String] {
        let urls = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map(\.path)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Not a drag out of the tray itself.
        guard sender.draggingSource == nil, !Self.paths(sender).isEmpty else { return [] }
        model.dropping = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        model.dropping ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { model.dropping = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.dropping = false
        let paths = Self.paths(sender)
        guard !paths.isEmpty else { return false }
        model.onDrop(paths)
        return true
    }
}

/// The tray's rows (EdgeTrayView.tsx): each file's icon and name, a ✕ to
/// take it out on hover; under them how many and Clear Tray. Empty, what to
/// do.
struct EdgeTrayBody: View {
    @ObservedObject var model: EdgeTrayModel
    @Environment(\.panelInk) private var ink
    static let empty = "Drop Files Here"

    var body: some View {
        VStack(spacing: 0) {
            if model.state.items.isEmpty {
                Text(Self.empty).launcherText(Look.Font.body, ink.soft)
                    .frame(maxWidth: .infinity)
                    .frame(height: Look.rowHeight)
                    .accessibilityAddTraits(.updatesFrequently)
            } else {
                rows
                foot
            }
        }
        .padding(Look.trayPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(model.dropping ? ink.active : Color.clear)
        .background(ink.tint)
        .modifier(FadeIn())
    }

    private var rows: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(model.state.items, id: \.id) { entry in
                        EdgeTrayRow(entry: entry, selected: entry.id == model.selected?.id, model: model).id(entry.id)
                    }
                }
            }
            .onChange(of: model.selectedId) { if let id = model.selectedId { scroller.scrollTo(id) } }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tray")
    }

    private var foot: some View {
        let shape = RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous)
        return HStack {
            Text(EdgeTrayRules.count(model.state.items.count)).launcherText(Look.Font.small, ink.soft)
            Spacer(minLength: 0)
            Button { model.onClear() } label: {
                Text("Clear Tray").launcherText(Look.Font.small, ink.soft)
                    .padding(.horizontal, Look.trayClearSide)
                    .frame(height: Look.trayClear)
                    .contentShape(shape)
            }
            .buttonStyle(TrayHoverStyle(shape: shape))
        }
        .padding(.horizontal, Look.trayFootSide)
        .frame(height: Look.barHeight)
    }
}

/// A button whose ground shows on hover (hover:bg-launcher-active).
struct TrayHoverStyle<S: Shape>: ButtonStyle {
    let shape: S
    @Environment(\.panelInk) private var ink
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { if over || configuration.isPressed { shape.fill(ink.active) } }
            .onHover { over = $0 }
    }
}

/// One file the tray holds.
struct EdgeTrayRow: View {
    let entry: Contract.EdgeTrayEntry
    let selected: Bool
    @ObservedObject var model: EdgeTrayModel
    @Environment(\.panelInk) private var ink
    @State private var over = false
    /// A drag of it began, and the core was asked to drag it out.
    @State private var dragging = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
        let button = RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous)
        HStack(spacing: Look.trayRowGap) {
            LineIcon(name: "File", size: Look.trayFileIcon, color: ink.token("soft"))
                .frame(width: Look.trayFileIcon, height: Look.trayFileIcon)
                .accessibilityHidden(true)
            Text(entry.name).launcherText(Look.Font.body, ink.ink).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.onRemove([entry.id]) } label: {
                LineIcon(name: "X", size: Look.trayRemoveIcon, color: ink.token("soft"))
                    .frame(width: Look.trayRemove, height: Look.trayRemove)
                    .contentShape(button)
            }
            .buttonStyle(TrayHoverStyle(shape: button))
            .opacity(over ? 1 : 0)
            .help("Remove from Tray")
            .accessibilityLabel(CloseName.remove(entry))
        }
        .padding(.horizontal, Look.trayRowSide)
        .frame(height: Look.rowHeight)
        .background { if selected { shape.fill(ink.active) } }
        .contentShape(shape)
        .onHover { over = $0 }
        .gesture(TapGesture(count: 2).onEnded { model.onAct("open", [entry.id]) })
        .simultaneousGesture(TapGesture().onEnded { model.selectedId = entry.id })
        .simultaneousGesture(
            DragGesture(minimumDistance: Look.trayDragStart)
                .onChanged { _ in
                    guard !dragging else { return }
                    dragging = true
                    model.selectedId = entry.id
                    model.onDragStart(entry.id)
                }
                .onEnded { _ in dragging = false })
        // What can be done with the file, as the core does it.
        .contextMenu {
            Button("Open") { model.onAct("open", [entry.id]) }
            Button("Show in Finder") { model.onAct("reveal", [entry.id]) }
            Button("AirDrop…") { model.onAct("airdrop", [entry.id]) }
            Button("Send To…") { model.onAct("tool", [entry.id]) }
            Divider()
            Button("Remove from Tray") { model.onRemove([entry.id]) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(EdgeTrayRules.rowLabel(entry))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Open") { model.onAct("open", [entry.id]) }
        .accessibilityAction(named: "Show in Finder") { model.onAct("reveal", [entry.id]) }
        .accessibilityAction(named: "Remove from Tray") { model.onRemove([entry.id]) }
    }
}
#endif
