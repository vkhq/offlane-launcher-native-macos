import Foundation

/// The menu bar icon's menu, built each time it opens: Open Launcher (with
/// its hotkey), the timers running with Cancel, Pause Clipboard History for
/// 5 Minutes (or Resume), Launcher Settings…, Quit (this app only; the
/// core keeps running), and last Quit Offlane (the core, and this app with
/// it: `QuitOfflane`). Above them, a line when something is wrong: the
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
        /// Puts every microphone back as it was before they were muted.
        case unmuteMics
        /// Lets the Mac sleep again.
        case stopAwake
        /// A gauge's Test Connection: `launcher.testConnection`.
        case testConnection
        /// Offlane's Activity Board, from a gauge's menu.
        case activityBoard
        /// One of the work session's commands, as its link.
        case workSession(WorkSession.Command)
        /// Ends the work session; `early` while it has work left, so the
        /// person is asked first.
        case endWorkSession(early: Bool)
        case settings
        case quit
        /// Offlane itself: asked of the core (`core.quit`).
        case quitOfflane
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
        /// An entry whose submenu lists `entries`.
        indirect case submenu(String, [Entry])
        case separator
    }

    /// How long Pause Clipboard History lasts: the core's pause (the
    /// reference's `PAUSE_MS`), named in the entry.
    public static let pauseMinutes = 5

    public static let productName = "Offlane Launcher"

    /// Beside the icon while every microphone is muted, in red: words, so
    /// VoiceOver says what it means.
    public static let micsMutedSign = "Mic Off"

    /// What the icon says when the pointer rests on it, and to VoiceOver.
    public static func toolTip(micsMuted: Bool) -> String {
        micsMuted ? "\(productName): Microphones Muted" : productName
    }

    /// The links the menu's Stop Staying Awake and Unmute All Microphones
    /// open (`launcher.deepLink`): the core's own commands, run by it.
    public static let stopAwakeLink = "offlane://run/command:system-stay-awake-stop"
    public static let unmuteMicsLink = "offlane://run/command:unmute-microphones"

    /// The longest name shown whole in a menu.
    static let maxName = 40

    /// A long name loses its middle, so its ending still tells what it is.
    public static func menuName(_ name: String) -> String {
        let letters = Array(name.unicodeScalars)
        guard letters.count > maxName else { return name }
        let half = (maxName - 1) / 2
        var short = String.UnicodeScalarView()
        short.append(contentsOf: letters[..<(maxName - 1 - half)])
        short.append("…")
        short.append(contentsOf: letters[(letters.count - half)...])
        return String(short)
    }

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
        if let session = WorkSession.line(menu?.workSession) {
            // Its goal, which shows it in the launcher, what is left of it,
            // and its commands. Ending it with work left asks first, which
            // the dots say.
            let early = WorkSession.endsEarly(session)
            entries += [
                .separator,
                .heading("Work Session"),
                .command(menuName(session.goal), .workSession(.view)),
                .line(WorkSession.menuDetail(session)),
                session.onBreak
                    ? .command("End Break", .workSession(.resume))
                    : .command("Take a Break", .workSession(.break)),
                .command(early ? "End Work Session…" : "End Work Session", .endWorkSession(early: early)),
            ]
        }
        if let awake = menu?.awake, !awake.isEmpty {
            entries.append(.separator)
            entries.append(.submenu(menuName(awake), [.command("Stop Staying Awake", .stopAwake)]))
        }
        if menu?.micsMuted == true {
            entries.append(.separator)
            entries.append(.heading("Microphones Muted"))
            entries.append(.command("Unmute All Microphones", .unmuteMics))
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
        entries.append(.command(QuitOfflane.title, .quitOfflane))
        return entries
    }
}

extension Contract.LauncherMenu {
    /// The menu as `launcher:menu` tells it (with when the next timer ends).
    public init(_ state: Contract.LauncherMenuState) {
        self.init(
            downloads: state.downloads, timers: state.timers, clipboard: state.clipboard,
            hotkey: state.hotkey, runs: state.runs, awake: state.awake, micsMuted: state.micsMuted,
            workSession: state.workSession, brightness: state.brightness, background: state.background)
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
