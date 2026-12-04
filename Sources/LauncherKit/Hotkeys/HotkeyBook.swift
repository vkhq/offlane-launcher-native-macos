import Foundation

/// The hotkeys the launcher holds: its own, which shows and hides the
/// panel, and each item's the person gave one (Settings › Aliases and
/// Hotkeys), as the core asks on `launcher:screen` (`holdHotkey`,
/// `registerHotkey`, `unregisterHotkey`, `turnOff`; each answered
/// `launcher.hotkeyResult`). It lets go of all of them while a hotkey field
/// records (so the keys pressed reach the field) and takes them back after.
/// Registering is the app's (`Registrar`); this keeps the book, so it is the
/// same on any Mac and in the tests.
@MainActor
public final class HotkeyBook {
    /// What a hotkey is for.
    public enum Target: Hashable, Sendable, Comparable {
        /// The launcher's own: shows and hides the panel.
        case launcher
        /// An item's, by its accelerator: the core is told it was pressed
        /// (`launcher.hotkeyPressed`) and runs the item.
        case item(String)
    }

    /// How a registration went.
    public enum Outcome: Hashable, Sendable {
        case held
        /// Another app (or another of this launcher's) holds it.
        case taken
        /// macOS refused it (its status).
        case refused(Int32)
        /// The text names no key this Mac has.
        case unreadable
    }

    /// What registers with macOS: `register` returns the outcome and, when
    /// held, a token to let go of it with.
    public struct Registrar {
        public var register: @MainActor (HotkeyCombo, @escaping @MainActor () -> Void) -> (Outcome, Int?)
        public var unregister: @MainActor (Int) -> Void

        public init(
            register: @escaping @MainActor (HotkeyCombo, @escaping @MainActor () -> Void) -> (Outcome, Int?),
            unregister: @escaping @MainActor (Int) -> Void
        ) {
            self.register = register
            self.unregister = unregister
        }
    }

    private struct Held {
        let accelerator: String
        let token: Int
    }

    private let registrar: Registrar
    /// What the core asked for, by target: accelerator text.
    public private(set) var wanted: [Target: String] = [:]
    /// What is held now.
    private var held: [Target: Held] = [:]
    /// How each wanted one went, the last time it was tried.
    public private(set) var outcomes: [Target: Outcome] = [:]
    /// While a hotkey field records, nothing is held.
    public private(set) var isPaused = false

    /// A hotkey was pressed.
    public var onPress: (Target) -> Void = { _ in }
    /// What is held changed (for the menu bar and Settings).
    public var onChange: () -> Void = {}

    public init(registrar: Registrar) {
        self.registrar = registrar
    }

    /// Holds exactly these: what changed is let go of and registered again,
    /// what is the same is kept as it is.
    public func want(_ new: [Target: String]) {
        wanted = new
        outcomes = outcomes.filter { new[$0.key] != nil }
        // While paused, it is tried as recording ends.
        guard !isPaused else { return }
        sync()
        onChange()
    }

    /// `registerHotkey`: an item's hotkey. While a field records it is
    /// counted as held, and taken as recording ends.
    @discardableResult
    public func register(item accelerator: String) -> Outcome {
        let target = Target.item(accelerator)
        wanted[target] = accelerator
        guard !isPaused else {
            outcomes[target] = .held
            return .held
        }
        sync()
        onChange()
        return outcomes[target] ?? .unreadable
    }

    /// `unregisterHotkey`: lets go of an item's hotkey.
    public func unregister(item accelerator: String) {
        let target = Target.item(accelerator)
        wanted[target] = nil
        outcomes[target] = nil
        letGo(target)
        onChange()
    }

    /// `turnOff`: the launcher is off; every hotkey goes.
    public func clear() {
        want([:])
    }

    /// A hotkey field is recording: nothing is held until `resume`.
    public func pause() {
        guard !isPaused else { return }
        isPaused = true
        for target in held.keys.sorted() { letGo(target) }
    }

    /// The field is done recording: everything wanted is held again.
    public func resume() {
        guard isPaused else { return }
        isPaused = false
        sync()
        onChange()
    }

    /// `holdHotkey`: `accelerator` as the launcher's hotkey: if macOS gives
    /// it, it is held in place of the one before; otherwise the one before
    /// stays. Recording pauses every hotkey, so this resumes them first.
    public func holdLauncher(_ accelerator: String) -> Outcome {
        resume()
        if held[.launcher]?.accelerator == accelerator { return .held }
        guard let combo = HotkeyCombo(accelerator: accelerator) else { return .unreadable }
        let (outcome, token) = registrar.register(combo) { [weak self] in self?.onPress(.launcher) }
        guard outcome == .held, let token else { return outcome }
        letGo(.launcher)
        held[.launcher] = Held(accelerator: accelerator, token: token)
        wanted[.launcher] = accelerator
        outcomes[.launcher] = .held
        onChange()
        return .held
    }

    /// Whether the launcher's own hotkey is held: true while it has none
    /// to hold (off), as the core's `hotkeyOk` says it.
    public var launcherOK: Bool {
        guard wanted[.launcher] != nil else { return true }
        return outcomes[.launcher] == .held
    }

    /// Lets go of what isn't wanted (or is wanted with other keys), then
    /// registers what is wanted and not held: the launcher's first, then
    /// the items' by id, so the launcher's wins a clash.
    private func sync() {
        for (target, now) in held where wanted[target] != now.accelerator { letGo(target) }
        for target in wanted.keys.sorted() where held[target] == nil {
            guard let accelerator = wanted[target] else { continue }
            guard let combo = HotkeyCombo(accelerator: accelerator) else {
                outcomes[target] = .unreadable
                continue
            }
            let (outcome, token) = registrar.register(combo) { [weak self] in self?.onPress(target) }
            outcomes[target] = outcome
            if outcome == .held, let token { held[target] = Held(accelerator: accelerator, token: token) }
        }
    }

    private func letGo(_ target: Target) {
        guard let was = held.removeValue(forKey: target) else { return }
        registrar.unregister(was.token)
    }
}
