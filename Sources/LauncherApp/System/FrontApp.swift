#if canImport(AppKit)
import AppKit
import CoreGraphics
import LauncherKit

/// The app in front as the panel shows (the panel doesn't activate, so it
/// is still the other app's turn): where its front window is, for Show On.
/// (The core learns which app is in front itself.)
enum FrontApp {
    /// The display of the process's frontmost window on screen, as macOS
    /// numbers displays; window bounds need no permission (their titles
    /// would).
    static func display(of pid: pid_t) -> Int? {
        guard let bounds = frontWindow(of: pid) else { return nil }
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        if CGGetDisplaysWithPoint(centre, 1, &display, &count) == .success, count > 0 { return Int(display) }
        return nil
    }

    /// The bounds of the process's frontmost window on screen, in the
    /// window server's coordinates (top left of the main display).
    static func frontWindow(of pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        // Front to back: the first of its windows in the normal layer.
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary)
            else { continue }
            return bounds
        }
        return nil
    }

    /// The centre of the front app's front window, in AppKit's screen
    /// coordinates: where Show On's "the front window's display" shows the
    /// panel. Nil when there is none (the pointer's display, then).
    @MainActor
    static func frontWindowCentre() -> CGPoint? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bounds = frontWindow(of: app.processIdentifier),
              let main = NSScreen.screens.first
        else { return nil }
        return CGPoint(x: bounds.midX, y: main.frame.maxY - bounds.midY)
    }

    /// The front app's front window, in AppKit's screen coordinates; nil
    /// when there is none.
    @MainActor
    static func frontWindowFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bounds = frontWindow(of: app.processIdentifier),
              let main = NSScreen.screens.first
        else { return nil }
        return CGRect(x: bounds.minX, y: main.frame.maxY - bounds.maxY, width: bounds.width, height: bounds.height)
    }
}
#endif
