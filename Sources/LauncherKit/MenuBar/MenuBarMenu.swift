import Foundation

/// The menu bar icon's menu, built each time it opens: Open Launcher (with
/// its hotkey), the timers running with Cancel, Pause Clipboard History for
/// 5 Minutes (or Resume), Launcher Settings…, and Quit (this app only; the
/// core keeps running). Above them, a line when something is wrong: the
/// core can't be reached, or the hotkey is taken. What the core lists
/// (timers, the pause) is the core's answer to `launcher.menu`.
public enum MenuBarMenu {
    /// What an entry does.
    public enum Command: Hashable, Sendable {
        case openLauncher
        case cancelTimer(itemId: String)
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

    /// How long Pause Clipboard History lasts.
    public static let pauseMinutes = 5

    public static let productName = "Offlane Launcher"

    /// The entries, from what the core listed (nil: it hasn't answered),
    /// the launcher's hotkey and whether it is held, and what to say of the
    /// connection when it isn't made.
    public static func entries(
        menu: LauncherAnswers.Menu?, hotkey: String?, hotkeyHeld: Bool, away: String?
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
                let title = timer.left.map { "\(timer.title) — \($0)" } ?? timer.title
                entries.append(.timer(title, cancel: .cancelTimer(itemId: timer.itemId)))
            }
        }
        if let clipboard = menu?.clipboard {
            entries.append(.separator)
            if clipboard.paused {
                let until = clipboard.until.map { " (Paused \($0))" } ?? ""
                entries.append(.command("Resume Clipboard History\(until)", .resumeClipboard))
            } else {
                entries.append(.command("Pause Clipboard History for \(pauseMinutes) Minutes", .pauseClipboard))
            }
        }
        entries.append(.separator)
        entries.append(.command("Launcher Settings…", .settings))
        entries.append(.separator)
        entries.append(.command("Quit \(productName)", .quit))
        return entries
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
