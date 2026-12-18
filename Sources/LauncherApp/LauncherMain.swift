#if canImport(AppKit)
import AppKit

@main
enum LauncherMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // A menu bar app: no Dock icon and no menu bar of its own.
        app.setActivationPolicy(.accessory)
        #if arch(arm64)
        MainSampler.startIfAsked()
        #endif
        withExtendedLifetime(delegate) { app.run() }
    }
}
#else
@main
enum LauncherMain {
    static func main() {
        print("Offlane Launcher runs on macOS only.")
    }
}
#endif
