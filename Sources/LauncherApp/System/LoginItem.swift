#if canImport(AppKit)
import AppKit
import LauncherKit
import ServiceManagement

/// Open at Login for this app, through macOS's login items
/// (`SMAppService.mainApp`): on, off, or asked for and turned off in System
/// Settings (needs approval), which Login Items there can turn on.
@MainActor
enum LoginItem {
    /// Whether this process is an app macOS can open at login: not a test
    /// runner or a bare executable.
    static var isApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static var state: LoginItemState {
        guard isApp else { return .unavailable }
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return .off
        @unknown default: return .off
        }
    }

    /// Turns it on or off; why it couldn't, if it couldn't.
    static func set(_ on: Bool) -> String? {
        guard isApp else { return LoginItemState.unavailable.note }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// System Settings › General › Login Items.
    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
#endif
