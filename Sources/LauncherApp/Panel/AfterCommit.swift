#if canImport(AppKit)
import AppKit

/// Runs a block once, at the end of the main run loop's current turn, after
/// its other observers (SwiftUI's update and Core Animation's commit) have
/// done their work.
@MainActor
enum AfterCommit {
    static func once(_ block: @escaping @MainActor () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max
        ) { _, _ in
            MainActor.assumeIsolated { block() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
#endif
