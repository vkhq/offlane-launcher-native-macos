import Foundation

/// What the screen's requests need of this Mac: the app's (AppKit), or a
/// test's. Each does what it is given.
@MainActor
public protocol ScreenHost: AnyObject {
    /// `turnOn`: the launcher is on; its panel can show.
    func turnOn()
    /// `turnOff`: the launcher is off; its panel goes (the hotkeys go with
    /// it, in the book).
    func turnOff()
    /// Has the person choose, in a dialog: an app, files, a folder.
    func choose(_ choice: Contract.LauncherChoice) async -> ScreenDriver.Choice
    /// What is selected in the app in front, the panel out of the way; nil
    /// for nothing, or if it can't be told.
    func selectedText() async -> String?
    /// macOS is to ask the person for Accessibility.
    func askAccessibility()
    /// The launcher is to open at login, or not.
    func setOpenAtLogin(_ on: Bool)
    /// A run the core follows near the pointer, as it goes (nil: gone).
    func follow(_ pill: Contract.PillView?)
    /// An overlay to show, or to change if one with its id shows: a note,
    /// an outline, a short list or the window grid, in a window of its own.
    func showOverlay(_ overlay: Contract.OverlayView)
    /// The overlay with this id goes.
    func hideOverlay(_ id: String)
}

/// The launcher as the core's screen (core release 1.4.0's L8): once the
/// connection is attached (`launcher.attach`), the core asks it on
/// `launcher:screen` to hold hotkeys, show dialogs, read the selection,
/// carry out effects it started itself and follow runs, and the screen
/// answers by method, naming the request's id (`launcher.hotkeyResult`,
/// `launcher.chosen`, `launcher.context`, `launcher.carriedOut`). What only
/// the screen knows (whether the panel shows, can paste, is trusted, opens
/// at login, has its menu bar icon) it tells with `launcher.context` as it
/// changes. Nothing here decides what the core decides.
@MainActor
public final class ScreenDriver {
    /// What the person chose in a dialog.
    public enum Choice: Sendable, Equatable {
        case paths([String])
        /// An app, by its path.
        case app(String)
        case cancelled
    }

    private let core: any CoreCaller
    public let hotkeys: HotkeyBook
    private weak var panel: PanelDriver?
    public weak var host: (any ScreenHost)?
    /// The run followed near the pointer, if any.
    public private(set) var following: String?
    /// The launcher's own hotkey was pressed.
    public var onLauncherHotkey: () -> Void = {}
    /// Another connection is the core's screen now (`launcher:detached`).
    public var onDetached: () -> Void = {}
    /// A call to the core failed.
    public var onError: (any Error) -> Void = { _ in }
    /// What was last told with `launcher.context`, to tell again on a new
    /// connection.
    public private(set) var told = Contract.LauncherScreenContext()

    public init(core: any CoreCaller, hotkeys: HotkeyBook, panel: PanelDriver?) {
        self.core = core
        self.hotkeys = hotkeys
        self.panel = panel
        hotkeys.onPress = { [weak self] target in self?.pressed(target) }
    }

    /// An event from the core; true if it was the screen's.
    @discardableResult
    public func event(_ topic: String, data: JSONValue) -> Bool {
        switch topic {
        case "launcher:screen":
            do {
                take(try data.decode(Contract.LauncherScreenRequest.self))
            } catch {
                ContractLog.note("\(topic): \(ContractLog.describe(error))")
            }
            return true
        case "launcher:detached":
            // From now on the core asks the other screen, even for runs of
            // this panel's (hiding it part way through, say).
            ContractLog.note("another connection is Offlane's screen now; the core's requests go there")
            onDetached()
            return true
        default:
            return false
        }
    }

    /// Tells the core what changed of what only the screen knows; the rest
    /// stays as told before.
    public func report(_ change: Contract.LauncherScreenContext) {
        var merged = told
        if let value = change.visible { merged.visible = value }
        if let value = change.canPaste { merged.canPaste = value }
        if let value = change.pasteReady { merged.pasteReady = value }
        if let value = change.trusted { merged.trusted = value }
        if let value = change.openAtLogin { merged.openAtLogin = value }
        if let value = change.menuBar { merged.menuBar = value }
        told = merged
        send(change)
    }

    /// A new connection: what the screen knows is told again (the core
    /// forgot it with the connection before).
    public func reattached() {
        var all = told
        all.selection = nil
        all.firstPaint = nil
        guard all != Contract.LauncherScreenContext() else { return }
        send(all)
    }

    private func send(_ context: Contract.LauncherScreenContext) {
        let core = core
        Task { @MainActor [weak self] in
            do {
                _ = try await core.call(Contract.Methods.Context.self, context)
            } catch {
                self?.onError(error)
            }
        }
    }

    private func take(_ request: Contract.LauncherScreenRequest) {
        switch request {
        case .turnOn:
            host?.turnOn()
        case .turnOff:
            hotkeys.clear()
            host?.turnOff()
        case .holdHotkey(let hold):
            answer(hold.id, ok: hotkeys.holdLauncher(hold.accelerator) == .held)
        case .registerHotkey(let register):
            answer(register.id, ok: hotkeys.register(item: register.accelerator) == .held)
        case .unregisterHotkey(let unregister):
            hotkeys.unregister(item: unregister.accelerator)
        case .choose(let choose):
            Task { @MainActor [weak self] in
                let choice = await self?.host?.choose(choose.choice) ?? .cancelled
                await self?.chosen(choose.id, choice)
            }
        case .selection(let selection):
            Task { @MainActor [weak self] in
                let text = await self?.host?.selectedText()
                let said = Contract.LauncherScreenContext(
                    selection: Contract.LauncherScreenContextSelection(id: selection.id, text: text))
                self?.send(said)
            }
        case .askAccessibility:
            host?.askAccessibility()
        case .openAtLogin(let login):
            host?.setOpenAtLogin(login.on)
        case .followRun(let follow):
            following = follow.runId
            askPill()
        case .runsChanged:
            askPill()
        case .effects(let effects):
            // Carried out at once, though a run of the panel's own may still
            // wait for its answer (the core hides the panel part way through
            // one); the core waits for `carriedOut` before going on.
            let kinds = effects.effects.map(\.kind).joined(separator: ", ")
            ContractLog.note("the core asked for \(kinds) (\(effects.id))")
            Task { @MainActor [weak self] in
                let ok = await self?.panel?.carryOutForCore(effects.effects) ?? false
                ContractLog.note("carried out \(kinds) (\(effects.id)): \(ok ? "done" : "not done")")
                await self?.call(Contract.Methods.CarriedOut.self, Contract.CarriedOutParams(id: effects.id, ok: ok))
            }
        case .overlay(let overlay):
            host?.showOverlay(overlay.view)
        case .overlayHide(let hide):
            host?.hideOverlay(hide.id)
        case .unknown:
            // Noted as it was read.
            break
        }
    }

    private func pressed(_ target: HotkeyBook.Target) {
        switch target {
        case .launcher:
            onLauncherHotkey()
        case .item(let accelerator):
            Task { @MainActor [weak self] in
                await self?.call(Contract.Methods.HotkeyPressed.self, Contract.HotkeyPressedParams(accelerator: accelerator))
            }
        }
    }

    private func answer(_ id: String, ok: Bool) {
        Task { @MainActor [weak self] in
            await self?.call(Contract.Methods.HotkeyResult.self, Contract.HotkeyResultParams(id: id, ok: ok))
        }
    }

    private func chosen(_ id: String, _ choice: Choice) async {
        let params: Contract.ChosenParams
        switch choice {
        case .paths(let paths) where !paths.isEmpty: params = Contract.ChosenParams(id: id, paths: paths)
        case .app(let path): params = Contract.ChosenParams(id: id, app: path)
        default: params = Contract.ChosenParams(id: id, cancelled: true)
        }
        await call(Contract.Methods.Chosen.self, params)
    }

    /// How the followed run goes now; once it has gone, it is let go of.
    private func askPill() {
        guard let runId = following else { return }
        let core = core
        Task { @MainActor [weak self] in
            do {
                let pill = try await core.call(Contract.Methods.PillOf.self, Contract.PillOfParams(runId: runId))
                guard let self, self.following == runId else { return }
                if pill == nil { self.following = nil }
                self.host?.follow(pill)
            } catch {
                self?.onError(error)
            }
        }
    }

    private func call<M: ContractMethod>(_ method: M.Type, _ params: M.Params) async {
        do {
            _ = try await core.call(method, params)
        } catch {
            ContractLog.note("\(M.name) failed: \(ContractLog.describe(error))")
            onError(error)
        }
    }
}
