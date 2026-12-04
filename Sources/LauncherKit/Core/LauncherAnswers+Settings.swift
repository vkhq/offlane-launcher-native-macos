import Foundation

/// What the native launcher asks of the core for its hotkeys, its menu bar
/// menu and its Settings window where today's contract has no shape for it
/// (the Electron app's main process did these for itself). Each is a
/// request for the core (see the plan's Native findings, batch 16); the
/// fake core serves them meanwhile.
extension LauncherAnswers {
    /// `launcher.hotkeys { launcher, items }`, a notice: which hotkeys this
    /// launcher holds now. It registers them (it is the app macOS gives
    /// them to), so `hotkeyOk` in the settings is its word.
    public static let hotkeysMethod = "launcher.hotkeys"
    /// The event that says the settings changed elsewhere (an item's hotkey
    /// set from ⌘K, another window): the whole state again.
    public static let settingsEvent = "launcher.settings"
    /// `launcher.menu`: what the menu bar's menu lists from the core
    /// (`Menu`), asked as the menu opens.
    public static let menuMethod = "launcher.menu"
    /// `launcher.clipboardPause { minutes }`: pauses clipboard history for
    /// so long (0 resumes it); answered with the menu as it is then.
    public static let clipboardPauseMethod = "launcher.clipboardPause"
    /// `launcher.settings.addExcludedApp { path }`: an app chosen in the
    /// launcher's own open panel, for clipboard history to leave alone.
    public static let addExcludedAppMethod = "launcher.settings.addExcludedApp"
    /// `launcher.settings.chooseScriptsFolder { path }`: a folder chosen in
    /// the launcher's own open panel, whose scripts become commands.
    public static let chooseScriptsFolderMethod = "launcher.settings.chooseScriptsFolder"

    /// Which hotkeys the launcher holds: its own, and each item's by id
    /// (false: another app has it, or macOS refused it).
    public struct HotkeysParams: Codable, Sendable, Equatable {
        public struct ItemHotkey: Codable, Sendable, Equatable {
            public var itemId: String
            public var ok: Bool

            public init(itemId: String, ok: Bool) {
                self.itemId = itemId
                self.ok = ok
            }
        }

        /// True while it has none to hold (the launcher is off).
        public var launcher: Bool
        public var items: [ItemHotkey]

        public init(launcher: Bool, items: [ItemHotkey]) {
            self.launcher = launcher
            self.items = items
        }
    }

    /// What the menu bar's menu shows of the core's: the timers running,
    /// and clipboard history's pause.
    public struct Menu: Codable, Sendable, Equatable {
        public struct Timer: Codable, Sendable, Equatable {
            /// What Cancel runs (`cancel-timer`) on.
            public var itemId: String
            public var title: String
            /// How long is left, as the core says it ("4:12 left").
            public var left: String?

            public init(itemId: String, title: String, left: String? = nil) {
                self.itemId = itemId
                self.title = title
                self.left = left
            }
        }

        /// Clipboard history while it is kept: paused or not.
        public struct Clipboard: Codable, Sendable, Equatable {
            public var paused: Bool
            /// When a pause ends, as the core says it ("until 14:05").
            public var until: String?

            public init(paused: Bool, until: String? = nil) {
                self.paused = paused
                self.until = until
            }
        }

        public var timers: [Timer]
        /// Nil while clipboard history is off: there is nothing to pause.
        public var clipboard: Clipboard?

        public init(timers: [Timer] = [], clipboard: Clipboard? = nil) {
            self.timers = timers
            self.clipboard = clipboard
        }

        private enum CodingKeys: String, CodingKey { case timers, clipboard }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            timers = try c.decodeIfPresent([Timer].self, forKey: .timers) ?? []
            clipboard = try c.decodeIfPresent(Clipboard.self, forKey: .clipboard)
        }
    }

    public struct ClipboardPauseParams: Codable, Sendable, Equatable {
        public var minutes: Int

        public init(minutes: Int) { self.minutes = minutes }
    }

    /// A path the person chose in one of the launcher's own panels.
    public struct PathParams: Codable, Sendable, Equatable {
        public var path: String

        public init(path: String) { self.path = path }
    }
}

extension CoreCaller {
    /// Tells the core which hotkeys the launcher holds.
    public func hotkeys(_ params: LauncherAnswers.HotkeysParams) async throws {
        try await notify(LauncherAnswers.hotkeysMethod, try JSONValue(encoding: params))
    }

    /// What the menu bar's menu lists now.
    public func menu() async throws -> LauncherAnswers.Menu {
        try await typed(LauncherAnswers.menuMethod, JSONValue.object(JSONObject()))
    }

    /// Pauses clipboard history for `minutes` (0 resumes it).
    public func pauseClipboard(minutes: Int) async throws -> LauncherAnswers.Menu {
        try await typed(LauncherAnswers.clipboardPauseMethod, LauncherAnswers.ClipboardPauseParams(minutes: minutes))
    }
}
