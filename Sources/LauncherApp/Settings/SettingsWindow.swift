#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import UniformTypeIdentifiers

/// The Settings window, as a Mac app's is: a toolbar of panes
/// (`NSTabViewController` in its toolbar style), each a grouped form, the
/// window's title the pane's. It comes to the front over the app in front
/// (the launcher being an accessory app, it is activated for it), reads
/// the settings again each time, and lets the hotkeys go back as it closes
/// mid-recording.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let model: SettingsModel
    let tabs = NSTabViewController()

    init(model: SettingsModel) {
        self.model = model
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? [] : [.crossfade, .allowUserInteraction]
        for kind in SettingsPaneKind.allCases {
            let host = NSHostingController(rootView: AnyView(kind.view(model)))
            host.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: host)
            // The window takes the pane's title, as a Mac app's Settings window does.
            host.title = kind.title
            item.label = kind.title
            item.identifier = kind.rawValue
            item.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.title = SettingsPaneKind.launcher.title
        window.setFrameAutosaveName("Offlane Launcher Settings")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Brings it to the front, over whatever app is in front.
    func present(_ pane: SettingsPaneKind? = nil) {
        if let pane, let index = SettingsPaneKind.allCases.firstIndex(of: pane) { tabs.selectedTabViewItemIndex = index }
        guard let window else { return }
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // The keys don't start in a hotkey field: recording would let go of
        // every hotkey just for opening Settings. A click or Tab starts it.
        if window.firstResponder is HotkeyRecorderView { window.makeFirstResponder(nil) }
        model.reload()
    }

    /// The pane shown.
    var pane: SettingsPaneKind {
        SettingsPaneKind.allCases[max(0, tabs.selectedTabViewItemIndex)]
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Back from System Settings: Login Items and Accessibility may have
        // changed there.
        model.reload()
    }

    func windowWillClose(_ notification: Notification) {
        model.recording(false)
    }

    /// Whether a dialog the core asks for goes on this window: it is the
    /// one in front.
    var takesDialogs: Bool { window?.isVisible == true && window?.isKeyWindow == true }

    /// An app (for clipboard history to leave alone) or a folder (for
    /// scripts), as the core asks, chosen in the system's open panel as a
    /// sheet on this window.
    func choose(_ choice: Contract.LauncherChoice) async -> ScreenDriver.Choice {
        guard let window else { return .cancelled }
        let app = choice == .app
        let panel = NSOpenPanel()
        panel.canChooseFiles = choice != .scriptsFolder
        panel.canChooseDirectories = choice == .scriptsFolder || choice == .fileOrFolder
        panel.canCreateDirectories = choice == .scriptsFolder
        panel.allowsMultipleSelection = choice == .files
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = "Choose"
        if app {
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.prompt = "Add"
            panel.message = "Copies made in this app won’t be kept in clipboard history."
        } else if choice == .scriptsFolder {
            panel.message = "Scripts in this folder become launcher commands."
        }
        let response = await panel.beginSheetModal(for: window)
        guard response == .OK, !panel.urls.isEmpty else { return .cancelled }
        return app ? .app(panel.urls[0].path) : .paths(panel.urls.map(\.path))
    }
}
#endif
