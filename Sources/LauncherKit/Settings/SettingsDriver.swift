import Foundation

/// The Settings window's side of the core: the settings as the core keeps
/// them (`launcher.settings.get`), each change sent as it is made
/// (`launcher.settings.set`, `launcher.bindings.remove`, `launcher.pins.remove`,
/// `launcher.excludedApps.*`, `launcher.scripts.*`,
/// `launcher.permissions.request`) and the state the core answers shown, the
/// core's own changes taken as they come (`launcher:settings`) and asked for
/// again on a new connection. What is wrong is said once, under the panes,
/// until the next change.
///
/// A new hotkey for the launcher is the core's to try: it asks this app to
/// hold it (`holdHotkey`) and says in `rejected` if macOS wouldn't give it.
@MainActor
public final class SettingsDriver {
    private let core: any CoreCaller
    /// The settings as last answered; nil until the core has answered.
    public private(set) var state: Contract.LauncherSettingsState?
    /// What went wrong with the last change, to say.
    public private(set) var error: String?
    /// What the last change did, when that isn't seen in the settings.
    public private(set) var note: String?
    /// Something changed: the state, the error or the note.
    public var onChange: () -> Void = {}
    /// New settings from the core (for the hotkeys and the menu bar icon).
    public var onState: (Contract.LauncherSettingsState) -> Void = { _ in }
    /// What the launcher learnt, or its whole database, was reset: rows
    /// kept for the panel may be ranked as they no longer are.
    public var onReset: () -> Void = {}
    /// Each change waits for the one before, so answers come in order.
    private var queue: Task<Void, Never>?

    public init(core: any CoreCaller) {
        self.core = core
    }

    /// Asks the core for the settings (on opening the window, and on a new
    /// connection).
    public func load() {
        perform { core in try await core.call(Contract.Methods.SettingsGet.self, Contract.Nothing()) }
    }

    /// One change, as the panes make them.
    public func set(_ patch: Contract.SettingsSetParams) {
        perform { core in try await core.call(Contract.Methods.SettingsSet.self, patch) }
    }

    /// A new hotkey for the launcher, as recorded: the core tries it (it
    /// asks this app to hold it); if macOS won't give it, the one before
    /// stays and the core says so (`rejected`).
    public func setHotkey(_ accelerator: String) {
        set(Contract.SettingsSetParams(hotkey: accelerator))
    }

    public func removeBinding(_ itemId: String) {
        perform { core in
            try await core.call(Contract.Methods.BindingsRemove.self, Contract.BindingsRemoveParams(itemId: itemId))
        }
    }

    public func removePin(_ id: String) {
        perform { core in try await core.call(Contract.Methods.PinsRemove.self, Contract.PinsRemoveParams(id: id)) }
    }

    public func removeExcludedApp(_ bundleId: String) {
        perform { core in
            try await core.call(Contract.Methods.ExcludedAppsRemove.self, Contract.ExcludedAppsRemoveParams(bundleId: bundleId))
        }
    }

    /// Add App…: the core asks this app to have the person choose one
    /// (`choose` `app` on `launcher:screen`), and answers with the settings.
    public func addExcludedApp() {
        perform { core in try await core.call(Contract.Methods.ExcludedAppsAdd.self, Contract.Nothing()) }
    }

    /// Choose…: the core asks this app to have the person choose the folder
    /// (`choose` `scripts-folder`), and checks it.
    public func chooseScriptsFolder() {
        perform { core in try await core.call(Contract.Methods.ScriptsChooseFolder.self, Contract.Nothing()) }
    }

    /// Opens the scripts folder (made first if there is none): the core's
    /// effects carried out, the settings shown.
    public func openScriptsFolder() {
        perform { [weak self] core in
            let answer = try await core.call(Contract.Methods.ScriptsOpenFolder.self, Contract.Nothing())
            await self?.carryOut(answer.effects)
            return answer.value
        }
    }

    public func turnOffScripts() {
        perform { core in try await core.call(Contract.Methods.ScriptsTurnOff.self, Contract.Nothing()) }
    }

    public func resetDatabase() {
        perform { [weak self] core in
            let state = try await core.call(Contract.Methods.SettingsResetDatabase.self, Contract.Nothing())
            self?.onReset()
            return state
        }
    }

    /// Forgets what the launcher learnt; said as a note, as nothing shown
    /// changes.
    public func resetLearning() {
        let core = core
        queued { [weak self] in
            _ = try await core.call(Contract.Methods.SettingsResetLearning.self, Contract.Nothing())
            self?.onReset()
            return SettingsText.learningReset
        }
    }

    /// One of the core's permissions: macOS asks, or System Settings opens
    /// (the core's effects, carried out).
    public func requestPermission(_ name: Contract.PermissionRowName) {
        let core = core
        queued { [weak self] in
            let answer = try await core.call(
                Contract.Methods.PermissionsRequest.self, Contract.PermissionsRequestParams(name: name))
            await self?.carryOut(answer.effects)
            return nil
        }
    }

    /// Carries out effects a settings method answered with (opening a
    /// folder, System Settings); nil: they are left alone with a log line.
    public var effects: (@MainActor ([Effect]) async -> Bool)?

    private func carryOut(_ list: [Effect]) async {
        guard !list.isEmpty else { return }
        if let effects { _ = await effects(list) } else { ContractLog.note("no host for the settings' effects") }
    }

    /// An event from the core; true if it was the settings'.
    @discardableResult
    public func event(_ topic: String, data: JSONValue) -> Bool {
        guard topic == "launcher:settings" else { return false }
        do {
            take(try data.decode(Contract.LauncherSettingsState.self), said: false)
        } catch {
            ContractLog.note("\(topic): \(ContractLog.describe(error))")
        }
        return true
    }

    /// A change that answers with the settings.
    private func perform(_ call: @escaping @MainActor @Sendable (any CoreCaller) async throws -> Contract.LauncherSettingsState) {
        let core = core
        enqueue { [weak self] in
            do {
                let state = try await call(core)
                self?.take(state, said: true)
            } catch {
                self?.failed(error)
            }
        }
    }

    /// A change that answers with nothing shown in the settings: its note.
    private func queued(_ call: @escaping @MainActor @Sendable () async throws -> String?) {
        enqueue { [weak self] in
            do {
                let note = try await call()
                self?.clear()
                self?.note = note
                self?.onChange()
            } catch {
                self?.failed(error)
            }
        }
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let before = queue
        queue = Task { @MainActor in
            await before?.value
            await work()
        }
    }

    /// Waits for every change asked so far to be answered (for tests).
    public func settled() async {
        await queue?.value
    }

    /// The core's answer: shown; a hotkey it couldn't have is said.
    private func take(_ new: Contract.LauncherSettingsState, said: Bool) {
        if said { clear() }
        state = new
        if said, let rejected = new.rejected { error = SettingsText.hotkeyRejected(rejected, kept: new.hotkey) }
        onState(new)
        onChange()
    }

    private func failed(_ error: any Error) {
        clear()
        self.error = SettingsText.failure(error)
        onChange()
    }

    private func clear() {
        error = nil
        note = nil
    }
}

/// The Settings window's words that follow from the settings, as the
/// reference's Settings page says them.
public enum SettingsText {
    public static func hotkeyRejected(_ accelerator: String, kept: String?) -> String {
        let tried = HotkeyCombo.display(accelerator)
        let still = kept.map { " \(HotkeyCombo.display($0)) still works." } ?? ""
        return "\(tried) couldn’t be set: another app or one of the launcher’s items is using it, or macOS refused it.\(still)"
    }

    /// Offered when the launcher's hotkey is taken (the reference's).
    public static let fallbackHotkey = "Control+Alt+Space"

    public static let learningReset = "Forgotten. Results are back to their plain order."

    public static func failure(_ error: any Error) -> String {
        if let error = error as? CoreCallError {
            if case .core(let core) = error { return core.message }
            return "Offlane didn’t answer: \(error)."
        }
        return error.localizedDescription
    }

    /// How a permission stands, in a word or two.
    public static func permission(_ state: Contract.PermissionRowState) -> String {
        switch state {
        case .granted: "Allowed"
        case .denied: "Not Allowed"
        case .unasked: "Not Asked Yet"
        default: "Unknown"
        }
    }

    /// What a permission is for.
    public static func permissionLabel(_ name: Contract.PermissionRowName) -> (label: String, note: String) {
        switch name {
        case .accessibility:
            ("Accessibility", "Lets Offlane paste into the app in front and read what is selected there.")
        case .finder:
            ("Control Finder", "Lets Offlane ask Finder what is selected, for the tools that take files.")
        case .systemEvents:
            ("Control System Events", "Lets Offlane run the commands that act on the system, such as Lock Screen.")
        default:
            (name.rawValue, "")
        }
    }

    /// Clipboard history's choices of how long to keep a copy, in days, with
    /// the one set if it isn't one of them.
    public static func retentionChoices(_ current: Int) -> [Int] {
        let choices = [1, 7, 30, 90]
        return choices.contains(current) ? choices : (choices + [current]).sorted()
    }

    public static func days(_ days: Int) -> String {
        days == 1 ? "1 Day" : "\(days) Days"
    }

    /// How long the second ↵ may take, in seconds.
    public static func confirmChoices(_ current: Int) -> [Int] {
        let choices = [2, 5]
        return choices.contains(current) ? choices : (choices + [current]).sorted()
    }

    public static func seconds(_ seconds: Int) -> String {
        seconds == 1 ? "1 Second" : "\(seconds) Seconds"
    }

    /// What a pinned or hidden row is.
    public static func pin(_ pin: Contract.PinRow) -> (note: String, button: String) {
        if pin.what == .hidden { return ("Hidden from the launcher", "Show") }
        guard let kind = pin.kind else { return ("Pinned", "Unpin") }
        let words: [String: String] = [
            "video": "videos", "audio": "audio", "image": "pictures", "pdf": "PDFs", "file": "files",
        ]
        return ("Pinned for \(words[kind.rawValue] ?? "files")", "Unpin")
    }

    /// What the scripts row says.
    public static func scripts(_ state: Contract.LauncherSettingsState) -> String {
        guard let folder = state.scriptsFolder else {
            return "Off. Your own scripts in one folder become launcher commands. Open Folder makes one in Offlane’s own folder; or choose one."
        }
        let count = state.scripts.count == 1 ? "1 script" : "\(state.scripts.count) scripts"
        return "\(folder): \(count) listed. Only files in the folder itself are listed: executable, yours, and changeable by you alone. Each is asked about before it first runs, and again when it changes. Turning this off forgets which you approved."
    }
}
