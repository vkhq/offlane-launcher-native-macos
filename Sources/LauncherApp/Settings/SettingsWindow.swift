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
    let tabs = SettingsTabs()

    init(model: SettingsModel) {
        self.model = model
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? [] : [.crossfade, .allowUserInteraction]
        for kind in SettingsPaneKind.allCases {
            let host = NSHostingController(rootView: AnyView(kind.view(model)))
            host.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: host)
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
        model.chooseApp = { [weak self] in await self?.choose(app: true) }
        model.chooseFolder = { [weak self] in await self?.choose(app: false) }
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

    /// An app (for clipboard history to leave alone) or a folder (for
    /// scripts), chosen in the system's open panel on this window.
    private func choose(app: Bool) async -> String? {
        guard let window else { return nil }
        let panel = NSOpenPanel()
        panel.canChooseFiles = app
        panel.canChooseDirectories = !app
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        if app {
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.prompt = "Add"
            panel.message = "Copies made in this app won’t be kept in clipboard history."
        } else {
            panel.prompt = "Choose"
            panel.message = "Scripts in this folder become launcher commands."
        }
        let response = await panel.beginSheetModal(for: window)
        return response == .OK ? panel.url?.path : nil
    }
}
/// The panes, the window titled after the one shown, as a Mac app's
/// Settings window is.
final class SettingsTabs: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let label = tabViewItem?.label { view.window?.title = label }
    }
}
#endif
