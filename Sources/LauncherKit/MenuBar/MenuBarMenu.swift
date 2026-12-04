import Foundation

/// The menu bar icon's menu, built each time it opens: Open Launcher (with
/// its hotkey), the timers running with Cancel, Pause Clipboard History for
/// 5 Minutes (or Resume), Launcher Settings…, and Quit (this app only; the
/// core keeps running). Above them, a line when something is wrong: the
/// core can't be reached, or the hotkey is taken. What the core lists
/// (timers, clipboard history's pause) is the core's answer to
/// `launcher.menu`, and again on `launcher:menu` when it changes.
public enum MenuBarMenu {
    /// What an entry does.
    public enum Command: Hashable, Sendable {
        case openLauncher
        /// `launcher.cancelTimer { id }`.
        case cancelTimer(id: String)
        case pauseClipboard
        case resumeClipboard
        case settings
        case quit
    }

    public enum Entry: Hashable, Sendable {
        /// A line that says something and does nothing.
        case line(String)
        /// A section's heading.
        case heading(String)
        /// Something to do; `hotkey` as accelerator text, shown beside it.
        case command(String, Command, hotkey: String? = nil)
        /// A timer: its name and what is left, and Cancel in its submenu.
        case timer(String, cancel: Command)
        case separator
    }

    /// How long Pause Clipboard History lasts: the core's pause (the
    /// reference's `PAUSE_MS`), named in the entry.
    public static let pauseMinutes = 5

    public static let productName = "Offlane Launcher"

    /// The entries, from what the core listed (nil: it hasn't answered),
    /// the launcher's hotkey and whether it is held, and what to say of the
    /// connection when it isn't made.
    public static func entries(
        menu: Contract.LauncherMenu?, hotkey: String?, hotkeyHeld: Bool, away: String?
    ) -> [Entry] {
        var entries: [Entry] = []
        if let away { entries.append(.line(away)) }
        if let hotkey, !hotkeyHeld { entries.append(.line("\(HotkeyCombo.display(hotkey)) is in use by another app")) }
        if !entries.isEmpty { entries.append(.separator) }
        entries.append(.command("Open Launcher", .openLauncher, hotkey: hotkeyHeld ? hotkey : nil))
        if let menu, !menu.timers.isEmpty {
            entries.append(.separator)
            entries.append(.heading("Timers"))
            for timer in menu.timers {
                let title = timer.ends.isEmpty ? timer.name : "\(timer.name) — ends at \(timer.ends)"
                entries.append(.timer(title, cancel: .cancelTimer(id: timer.id)))
            }
        }
        switch menu?.clipboard {
        case .paused?:
            entries.append(.separator)
            entries.append(.command("Resume Clipboard History", .resumeClipboard))
        case .on?:
            entries.append(.separator)
            entries.append(.command("Pause Clipboard History for \(pauseMinutes) Minutes", .pauseClipboard))
        default:
            // Off, or not said: nothing to pause.
            break
        }
        entries.append(.separator)
        entries.append(.command("Launcher Settings…", .settings))
        entries.append(.separator)
        entries.append(.command("Quit \(productName)", .quit))
        return entries
    }
}

extension Contract.LauncherMenu {
    /// The menu as `launcher:menu` tells it (with when the next timer ends).
    public init(_ state: Contract.LauncherMenuState) {
        self.init(
            outputs: state.outputs, downloads: state.downloads, timers: state.timers, clipboard: state.clipboard,
            hotkey: state.hotkey, runs: state.runs, background: state.background)
    }
}

/// Whether the launcher opens at login (macOS's login items, for this
/// app), as Settings shows it.
public enum LoginItemState: Hashable, Sendable {
    case on
    case off
    /// Asked for, but turned off in System Settings › General › Login Items.
    case needsApproval
    /// Not where it can be one (a build run from elsewhere than an app).
    case unavailable

    /// The note under the switch.
    public var note: String {
        switch self {
        case .on, .off: "Starts the launcher with your Mac, ready for its hotkey, with no window."
        case .needsApproval: "macOS has it turned off. Turn Offlane Launcher on in System Settings › General › Login Items."
        case .unavailable: "Only in the installed app."
        }
    }
}
