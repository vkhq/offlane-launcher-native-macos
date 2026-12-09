#if canImport(AppKit)
import AppKit
import Carbon
import LauncherKit

/// What pasting and reading the selection need on this Mac: the
/// clipboard's items by type, the app in front and secure input from
/// macOS, and what needs Accessibility (keys posted in the app in front,
/// its focused field's selected text, whether it is allowed) from
/// Offlane's core, which holds the grant: the launcher needs none.
@MainActor
final class MacPasteSystem: PasteSystem {
    let pasteboard: NSPasteboard
    let access: CoreAccess

    init(pasteboard: NSPasteboard = .general, access: CoreAccess) {
        self.pasteboard = pasteboard
        self.access = access
    }

    var changeCount: Int { pasteboard.changeCount }

    /// Everything on it, by item and type; nil if that is more than
    /// `maxBytes`, it holds files that would be made only when asked for, or
    /// it changes as it is read.
    func readItems(maxBytes: Int) -> PasteboardItems? {
        let count = pasteboard.changeCount
        var total = 0
        var items: PasteboardItems = []
        for item in pasteboard.pasteboardItems ?? [] {
            var entries: [PasteboardEntry] = []
            for type in item.types {
                if type.rawValue.contains("promised-file") { return nil }
                guard let data = item.data(forType: type) else { continue }
                total += data.count
                if total > maxBytes { return nil }
                entries.append(PasteboardEntry(type.rawValue, data))
            }
            items.append(entries)
        }
        return pasteboard.changeCount == count ? items : nil
    }

    func writeItems(_ items: PasteboardItems) -> Int? {
        let written = items.map { entries in
            let item = NSPasteboardItem()
            for entry in entries { item.setData(entry.data, forType: NSPasteboard.PasteboardType(entry.type)) }
            return item
        }
        pasteboard.clearContents()
        if !written.isEmpty && !pasteboard.writeObjects(written) { return nil }
        return pasteboard.changeCount
    }

    func readText() -> String { pasteboard.string(forType: .string) ?? "" }

    var frontmostPid: Int? {
        NSWorkspace.shared.frontmostApplication.map { Int($0.processIdentifier) }
    }

    func activate(_ pid: Int) -> Bool {
        NSRunningApplication(processIdentifier: pid_t(pid))?.activate() ?? false
    }

    /// What is selected in the app's focused field, "" for nothing; nil if
    /// it doesn't say. Offlane's core reads it, as it holds Accessibility.
    func selectedText(_ pid: Int) async -> String? {
        await access.selectedText(pid)
    }

    /// Only these keys: nothing the core sends can choose others. Offlane's
    /// core posts them, as it holds Accessibility; never while secure input
    /// is on.
    func post(_ keys: PostedKeys) async -> Bool {
        guard !IsSecureEventInputEnabled() else { return false }
        return await access.post(keys)
    }

    /// Several, in order, in one call to the core (a long snippet's ⌫s,
    /// ⌘V, delimiter and ←s); how many of the first were posted.
    func post(_ keys: [PostedKeys]) async -> Int {
        guard !IsSecureEventInputEnabled() else { return 0 }
        return await access.post(keys)
    }

    var secureInput: Bool { IsSecureEventInputEnabled() }
    /// Whether Offlane has Accessibility, as its core says.
    var trusted: Bool {
        get async { await access.trusted() }
    }
}
#endif
