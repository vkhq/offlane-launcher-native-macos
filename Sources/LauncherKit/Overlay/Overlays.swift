import Foundation

/// A window an overlay is drawn in, made by the app (tests make their own).
@MainActor
public protocol OverlayWindow: AnyObject {
    /// Puts it at a rectangle in the core's screen points (top left, y down).
    func setBounds(_ bounds: OverlayRules.Rect)
    func setClickThrough(_ on: Bool)
    /// What it draws; nil, nothing.
    func send(_ view: Contract.OverlayView?)
    func show()
    func hide()
    func destroy()
}

/// The overlays shown, by id, the oldest first: which window each is in,
/// where it goes, how long it stays, and what is told of a press or a
/// grid's input. At most four show; one more takes the oldest's place. A
/// window let go is kept for the next of its kind (one of each), so
/// showing one is quick. A lock alone has a window on every display, so the
/// keyboard's being locked is seen, and its Unlock button reached, wherever
/// the person looks. The reference's `Overlays`, as the screen does it.
@MainActor
public final class Overlays {
    public struct Deps {
        /// A new window of a kind; the closure is for when it loses the keys.
        public var make: @MainActor (OverlayRules.Kind, @escaping @MainActor () -> Void) -> OverlayWindow
        /// The pointer, in the core's screen points.
        public var pointer: @MainActor () -> OverlayRules.Point
        /// The work area of the display a point is on.
        public var workArea: @MainActor (OverlayRules.Point) -> OverlayRules.Rect
        /// The whole of every display, the one with the pointer first.
        public var displays: @MainActor () -> [OverlayRules.Rect]
        public var pressed: @MainActor (_ id: String, _ itemId: String?) -> Void
        public var input: @MainActor (_ id: String, _ input: Contract.GridInput) -> Void
        /// Runs a closure after a time; gives back what cancels it.
        public var later: @MainActor (_ ms: Double, _ run: @escaping @MainActor () -> Void) -> (() -> Void)

        public init(
            make: @escaping @MainActor (OverlayRules.Kind, @escaping @MainActor () -> Void) -> OverlayWindow,
            pointer: @escaping @MainActor () -> OverlayRules.Point,
            workArea: @escaping @MainActor (OverlayRules.Point) -> OverlayRules.Rect,
            displays: @escaping @MainActor () -> [OverlayRules.Rect] = { [] },
            pressed: @escaping @MainActor (String, String?) -> Void,
            input: @escaping @MainActor (String, Contract.GridInput) -> Void,
            later: (@MainActor (Double, @escaping @MainActor () -> Void) -> (() -> Void))? = nil
        ) {
            self.make = make
            self.pointer = pointer
            self.workArea = workArea
            self.displays = displays
            self.pressed = pressed
            self.input = input
            self.later = later ?? Overlays.clock
        }
    }

    private struct Shown {
        var view: Contract.OverlayView
        var window: OverlayWindow
        /// A lock's windows on the other displays, made for it alone.
        var others: [OverlayWindow] = []
        var kind: OverlayRules.Kind
        var cancel: (() -> Void)?
    }

    private let deps: Deps
    private var shown: [(id: String, shown: Shown)] = []
    private var spare: [OverlayRules.Kind: OverlayWindow] = [:]

    public init(_ deps: Deps) {
        self.deps = deps
    }

    static func clock(_ ms: Double, _ run: @escaping @MainActor () -> Void) -> (() -> Void) {
        let task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(ms, 0) * 1_000_000))
            if !Task.isCancelled { run() }
        }
        return { task.cancel() }
    }

    /// Which overlays show, by id, the oldest first.
    public var ids: [String] { shown.map(\.id) }

    public func view(_ id: String) -> Contract.OverlayView? { find(id)?.view }

    private func find(_ id: String) -> Shown? { shown.first { $0.id == id }?.shown }

    /// Shows an overlay the core asked for, or shows it again changed in
    /// its own window. One that isn't one is not shown; false.
    @discardableResult
    public func show(_ asked: Contract.OverlayView) -> Bool {
        guard let view = OverlayRules.overlay(asked) else { return false }
        let kind = OverlayRules.kind(view)
        if let before = find(view.id), before.kind != kind { hide(view.id) }
        let kept = find(view.id)
        kept?.cancel?()
        if kept == nil, shown.count >= OverlayRules.maxOverlays, let oldest = shown.first { hide(oldest.id) }
        let window = kept?.window ?? take(kind)
        // The displays may have changed since a lock was last drawn: those
        // on the others are made afresh each time.
        for other in kept?.others ?? [] { other.destroy() }
        var others: [OverlayWindow] = []
        let pointer = deps.pointer()
        let displays = kind == .lock ? deps.displays() : []
        if let first = displays.first {
            put(window, view, first)
            for display in displays.dropFirst() {
                // A lock's window never takes the keys, so never loses them.
                let other = deps.make(kind) {}
                put(other, view, display)
                others.append(other)
            }
        } else {
            let area = deps.workArea(OverlayRules.anchor(view.place, pointer: pointer))
            put(window, view, OverlayRules.bounds(view, pointer: pointer, area: area))
        }
        var entry = Shown(view: view, window: window, others: others, kind: kind, cancel: nil)
        if let ms = view.ms {
            entry.cancel = deps.later(ms) { [weak self] in
                guard let self, self.find(view.id)?.view == view else { return }
                self.hide(view.id)
            }
        }
        if let at = shown.firstIndex(where: { $0.id == view.id }) {
            shown[at].shown = entry
        } else {
            shown.append((view.id, entry))
        }
        return true
    }

    /// Puts a window where it goes, tells it what to show, and shows it.
    private func put(_ window: OverlayWindow, _ view: Contract.OverlayView, _ bounds: OverlayRules.Rect) {
        window.setBounds(bounds)
        window.setClickThrough(view.clickThrough)
        window.send(view)
        window.show()
    }

    public func hide(_ id: String) {
        guard let at = shown.firstIndex(where: { $0.id == id }) else { return }
        let gone = shown.remove(at: at).shown
        gone.cancel?()
        for other in gone.others { other.destroy() }
        gone.window.hide()
        gone.window.send(nil)
        if spare[gone.kind] != nil {
            gone.window.destroy()
        } else {
            spare[gone.kind] = gone.window
        }
    }

    /// Every overlay gone: the launcher turned off, another is the screen,
    /// or the core went away.
    public func hideAll() {
        for id in ids { hide(id) }
    }

    public func destroy() {
        hideAll()
        for window in spare.values { window.destroy() }
        spare.removeAll()
    }

    /// A press on the overlay in `window`: told to the core if it is one
    /// that takes it; true if told.
    @discardableResult
    public func pressed(in window: OverlayWindow, itemId: String?) -> Bool {
        guard let entry = shown.first(where: { $0.shown.window === window || $0.shown.others.contains { $0 === window } })?.shown,
              let press = OverlayRules.press(entry.view, itemId: itemId)
        else { return false }
        deps.pressed(entry.view.id, press)
        return true
    }

    /// Input on the grid in `window`, a drag's point from the grid's top
    /// left: told to the core on the screen; true if told.
    @discardableResult
    public func input(in window: OverlayWindow, _ input: Contract.GridInput) -> Bool {
        guard let entry = shown.first(where: { $0.shown.window === window })?.shown,
              let told = OverlayRules.input(entry.view, input)
        else { return false }
        deps.input(entry.view.id, told)
        return true
    }

    /// A grid's window lost the keys (the person went to another app): the
    /// grid is left, as Esc leaves it.
    private func lostKeys(_ window: OverlayWindow) {
        guard let entry = shown.first(where: { $0.shown.window === window })?.shown, entry.kind == .grid else { return }
        deps.input(entry.view.id, Contract.GridInput(key: "escape"))
    }

    private func take(_ kind: OverlayRules.Kind) -> OverlayWindow {
        if let window = spare.removeValue(forKey: kind) { return window }
        let made = Made()
        let window = deps.make(kind) { [weak self, made] in
            guard let self, let window = made.window else { return }
            self.lostKeys(window)
        }
        made.window = window
        return window
    }

    /// The window just made, held weakly by its own closure.
    private final class Made {
        weak var window: OverlayWindow?
    }
}
