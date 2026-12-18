import Foundation

/// The window the tray is drawn in (the app's, or a test's).
@MainActor
public protocol EdgeTrayWindow: AnyObject {
    /// Shows it at `bounds` (core screen points) with `state`'s rows.
    func show(_ state: Contract.EdgeTrayState, at bounds: OverlayRules.Rect)
    /// What it holds changed while it shows.
    func update(_ state: Contract.EdgeTrayState)
    func hide()
    /// Something keeps it open whatever the pointer does: its menu, a drag
    /// out of it, or the keys.
    var isHeld: Bool { get }
}

/// The Top-Edge Tray, as the screen runs it: what the core says it holds
/// (`launcher:edge-tray`) and where each display's hot zone and tray are
/// (`launcher.edgeTray.zones`); a watch of the pointer and the drag, often
/// while anything may happen and seldom otherwise, that opens the tray as
/// a drag reaches a zone and closes it once the pointer has gone; and what
/// is dropped on it and done to its rows, told to the core, whose effects
/// are carried out as a run's. Nothing is watched while the core names no
/// zone (the tray is off, or there is no core).
@MainActor
public final class EdgeTray {
    public struct Deps {
        /// The pointer, in core screen points.
        public var pointer: @MainActor () -> OverlayRules.Point
        /// Which mouse buttons are down; bit 0 is the left.
        public var buttons: @MainActor () -> Int
        /// Rises as a drag begins, anywhere (the drag pasteboard's count).
        public var dragCount: @MainActor () -> Int
        /// The window, made once, when first wanted.
        public var make: @MainActor () -> EdgeTrayWindow
        /// Runs `run` after `ms`; the returned closure cancels it.
        public var later: @MainActor (Double, @escaping @MainActor () -> Void) -> (() -> Void)
        /// Milliseconds on a steady clock.
        public var now: @MainActor () -> Double
        /// The core's effects, carried out as a run's.
        public var carryOut: @MainActor ([Effect]) async -> Void
        /// A call failed, or the core said something for the person.
        public var note: @MainActor (String) -> Void

        public init(
            pointer: @escaping @MainActor () -> OverlayRules.Point,
            buttons: @escaping @MainActor () -> Int,
            dragCount: @escaping @MainActor () -> Int,
            make: @escaping @MainActor () -> EdgeTrayWindow,
            later: @escaping @MainActor (Double, @escaping @MainActor () -> Void) -> (() -> Void),
            now: @escaping @MainActor () -> Double,
            carryOut: @escaping @MainActor ([Effect]) async -> Void,
            note: @escaping @MainActor (String) -> Void
        ) {
            self.pointer = pointer
            self.buttons = buttons
            self.dragCount = dragCount
            self.make = make
            self.later = later
            self.now = now
            self.carryOut = carryOut
            self.note = note
        }
    }

    private let deps: Deps
    private var core: (any CoreCaller)?
    public private(set) var state = Contract.EdgeTrayState(items: [], full: false)
    public private(set) var zones: [Contract.EdgeTrayZone] = []
    private var watch = EdgeTrayWatch()
    private var window: EdgeTrayWindow?
    /// The zone the tray shows under, while it does.
    public private(set) var shownAt: Contract.EdgeTrayZone?
    private var cancelTick: (() -> Void)?
    private let start: Double

    public init(_ deps: Deps) {
        self.deps = deps
        start = deps.now()
    }

    public var isShown: Bool { shownAt != nil }

    // MARK: From the core

    /// A connection to the core: what the tray holds and its zones asked
    /// for; none, the tray closes and nothing is watched.
    public func attach(_ core: (any CoreCaller)?) {
        self.core = core
        guard let core else {
            zones = []
            close()
            stopWatching()
            return
        }
        Task { [weak self] in
            do {
                let state = try await core.call(Contract.Methods.EdgeTrayState.self, Contract.Nothing())
                self?.take(state)
            } catch {}
            await self?.askZones()
        }
    }

    /// The displays changed (or the core may have turned the tray on or
    /// off): their zones asked for again.
    public func askZones() async {
        guard let core else { return }
        do {
            let zones = try await core.call(Contract.Methods.EdgeTrayZones.self, Contract.Nothing())
            take(zones: zones)
        } catch {
            take(zones: [])
        }
    }

    public func take(zones: [Contract.EdgeTrayZone]) {
        self.zones = zones.filter { $0.zone.width > 0 && $0.zone.height > 0 && $0.tray.width > 0 && $0.tray.height > 0 }
        if self.zones.isEmpty {
            close()
            stopWatching()
        } else if cancelTick == nil {
            tick()
        }
    }

    /// What the tray holds, from the core's topic or an answer.
    public func take(_ state: Contract.EdgeTrayState) {
        self.state = state
        window?.update(state)
    }

    /// The core's events about the tray; true if it was one.
    @discardableResult
    public func event(_ topic: String, data: JSONValue) -> Bool {
        guard topic == "launcher:edge-tray" else { return false }
        if let state = try? data.decode(Contract.EdgeTrayState.self) { take(state) }
        return true
    }

    // MARK: The watch

    private func stopWatching() {
        cancelTick?()
        cancelTick = nil
        watch = EdgeTrayWatch()
    }

    /// The zone whose display the pointer is on: the one it is nearest.
    func zone(for pointer: OverlayRules.Point) -> Contract.EdgeTrayZone? {
        zones.min { distance($0, pointer) < distance($1, pointer) }
    }

    private func distance(_ zone: Contract.EdgeTrayZone, _ point: OverlayRules.Point) -> Double {
        let r = zone.zone
        let dx = max(r.x - point.x, 0, point.x - (r.x + r.width))
        let dy = max(r.y - point.y, 0, point.y - (r.y + r.height))
        return dx * dx + dy * dy
    }

    private static func rect(_ r: Contract.TrayRect) -> OverlayRules.Rect {
        OverlayRules.Rect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    /// Whether the pointer's events wake the watch (`pointerEvent`): then,
    /// while nothing can change without one (no tray, no button down, no
    /// rest on the zone being timed), no look is scheduled, so a still Mac
    /// wakes nothing; otherwise it looks every `idleTickMs` all the same.
    public var wokenByEvents = false
    /// When the last look was (`deps.now`).
    private var lastLook: Double?

    /// The pointer moved or a button went down or up, anywhere: a look,
    /// unless one is due already, no sooner than `idleTickMs` after the last.
    public func pointerEvent() {
        guard cancelTick == nil, !zones.isEmpty else { return }
        let since = lastLook.map { deps.now() - $0 } ?? .infinity
        let wait = max(0, EdgeTrayRules.idleTickMs - since)
        cancelTick = deps.later(wait) { [weak self] in self?.tick() }
    }

    /// One look, then the next one scheduled.
    func tick() {
        cancelTick = nil
        lastLook = deps.now()
        let pointer = deps.pointer()
        guard let near = shownAt ?? zone(for: pointer) else { return }
        let look = TrayLook(
            ms: deps.now() - start, buttons: deps.buttons(), dragCount: deps.dragCount(), pointer: pointer,
            zone: Self.rect(near.zone), tray: shownAt.map { Self.rect($0.tray) }, count: state.items.count,
            held: window?.isHeld ?? false)
        switch watch.look(look) {
        case .open?: open(near)
        case .close?: close()
        case nil: break
        }
        let next = watch.nextTick(
            buttons: look.buttons, tray: shownAt.map { Self.rect($0.tray) }, pointer: pointer, zone: look.zone)
        // Nothing can change until the pointer moves or a button does: an
        // event will say when to look again. (Near the edge but not resting
        // on the zone counts as nothing: moving onto it is an event.) A
        // tray shown, a button held (a drag from another app may send no
        // events here) or a rest on the zone being timed keep it looking.
        if wokenByEvents && shownAt == nil && look.buttons & 1 == 0 && !watch.isWatching { return }
        cancelTick = deps.later(next) { [weak self] in self?.tick() }
    }

    private func open(_ zone: Contract.EdgeTrayZone) {
        let window = window ?? deps.make()
        self.window = window
        shownAt = zone
        window.show(state, at: Self.rect(zone.tray))
    }

    /// Closes it: Esc, or the pointer gone.
    public func close() {
        guard shownAt != nil else { return }
        shownAt = nil
        window?.hide()
    }

    // MARK: From the person

    /// Files let go of on it: whole paths only, each once.
    public func dropped(_ paths: [String]) {
        guard let core, let paths = EdgeTrayRules.droppedPaths(paths) else { return }
        Task { [weak self] in
            do {
                let answer = try await core.call(Contract.Methods.EdgeTrayAdd.self, Contract.EdgeTrayAddParams(paths: paths))
                guard let self else { return }
                self.take(Contract.EdgeTrayState(items: answer.items, full: answer.full))
                if let note = answer.note { self.deps.note(note) }
            } catch {
                self?.deps.note("Couldn’t add to the tray.")
            }
        }
    }

    /// Rows taken out of it.
    public func remove(_ ids: [String]) {
        guard let core, !ids.isEmpty else { return }
        Task { [weak self] in
            do {
                self?.take(try await core.call(Contract.Methods.EdgeTrayRemove.self, Contract.EdgeTrayRemoveParams(ids: ids)))
            } catch {}
        }
    }

    /// Everything taken out of it.
    public func clear() {
        guard let core, !state.items.isEmpty else { return }
        Task { [weak self] in
            do { self?.take(try await core.call(Contract.Methods.EdgeTrayClear.self, Contract.Nothing())) } catch {}
        }
    }

    /// What the core does with rows: opens them, shows them in Finder,
    /// drags them out, sends them to a tool or by AirDrop; its effects
    /// carried out as a run's.
    public func act(_ action: Contract.EdgeTrayActParamsAction, ids: [String]) {
        let known = Set(state.items.map(\.id))
        guard let core, !ids.isEmpty, ids.allSatisfy(known.contains) else { return }
        Task { [weak self] in
            do {
                let answer = try await core.call(Contract.Methods.EdgeTrayAct.self, Contract.EdgeTrayActParams(action: action, ids: ids))
                await self?.deps.carryOut(answer.effects)
            } catch {
                self?.deps.note("Couldn’t do that.")
            }
        }
    }
}
