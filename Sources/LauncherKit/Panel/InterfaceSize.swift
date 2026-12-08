import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The size everything in the panel is drawn at, as the person chose it
/// in Settings (the core's panel.ts): the panel and all in it are scaled
/// together, as the page's `zoom` does.
public enum InterfaceSize {
    public static let small = "small"
    public static let standard = "default"
    public static let large = "large"

    /// How much larger than the design everything is drawn
    /// (--launcher-scale-*).
    public static func scale(_ size: String) -> Double {
        switch size {
        case small: return Tokens.Panel.scaleSmall
        case large: return Tokens.Panel.scaleLarge
        default: return Tokens.Panel.scaleDefault
        }
    }

    /// A length of the design at this size, in whole points.
    public static func scaled(_ length: Double, _ size: String) -> Double {
        PanelPlacement.jsRound(length * scale(size))
    }
}

extension PanelPlacement {
    /// The panel's height when only its search field shows (size.ts).
    public static var slimHeight: Double { Double(Tokens.Panel.slimHeight) }

    /// The panel's height at a size on a work area this tall.
    public static func height(workAreaHeight: Double, size: String) -> Double {
        min(InterfaceSize.scaled(Double(Look.panelHeight), size), (workAreaHeight * Tokens.Panel.maxShare).rounded(.down))
    }

    /// The panel's frame on a display whose work area is `area`, at a
    /// size; `slim`, only as tall as its search field. Its top stays where
    /// it is whichever height it has.
    public static func frame(in area: CGRect, size: String, slim: Bool) -> CGRect {
        let width = InterfaceSize.scaled(Double(Look.panelWidth), size)
        let height = slim ? InterfaceSize.scaled(slimHeight, size) : height(workAreaHeight: area.height, size: size)
        let x = jsRound(area.minX + (area.width - width) / 2)
        let top = area.maxY - jsRound(area.height * topShare)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }

    /// The panel's corner at a size.
    public static func radius(size: String) -> Double {
        Double(Look.panelRadius) * InterfaceSize.scale(size)
    }

    /// Which display the panel shows on (the core's `displayFor`): the
    /// main one; the one most of the front window is on; else the one the
    /// pointer is on, or nearest. Frames in one space, whichever way y
    /// grows. Nil with no displays.
    public static func display(
        showOn: String, displays: [CGRect], main: Int?, cursor: CGPoint, frontWindow: CGRect?
    ) -> Int? {
        guard !displays.isEmpty else { return nil }
        if showOn == "main" { return main.flatMap { displays.indices.contains($0) ? $0 : nil } ?? 0 }
        if showOn == "key-window", let frontWindow {
            var best: Int?
            var most = 0.0
            for (index, display) in displays.enumerated() {
                let width = min(display.maxX, frontWindow.maxX) - max(display.minX, frontWindow.minX)
                let height = min(display.maxY, frontWindow.maxY) - max(display.minY, frontWindow.minY)
                let shared = width > 0 && height > 0 ? Double(width * height) : 0
                if shared > most {
                    best = index
                    most = shared
                }
            }
            if let best { return best }
        }
        return display(nearest: cursor, among: displays)
    }
}

/// The first-run walkthrough's own rules (the reference's walkthrough.ts):
/// where a step is drawn and what the keys do there. What the steps are
/// and say is the core's.
public enum WalkRules {
    public enum Place: String, Sendable, Equatable {
        /// In place of the list: the step is all there is to do.
        case page
        /// A card over the rows, which are tried while it shows.
        case card
    }

    /// Where the step is drawn now; nil, nowhere (a view is open over it,
    /// or something is held).
    public static func place(step: String?, view: Bool, held: Bool) -> Place? {
        guard let step, !view else { return nil }
        if step == Contract.WalkStep.`try`.rawValue { return .card }
        return held ? nil : .page
    }

    public enum PageStep: String, Sendable, Equatable {
        case next, hide
        case stopRecording = "stop-recording"
    }

    /// A key on the step's page. `plain`: no modifier held; `onButton`:
    /// one of its buttons has the keys (↵ is its own press then).
    public static func pageKey(key: String, plain: Bool, isRepeat: Bool, recording: Bool, onButton: Bool) -> PageStep? {
        guard plain, !isRepeat else { return nil }
        if key == "Escape" { return recording ? .stopRecording : .hide }
        if recording { return nil }
        return key == "Enter" && !onButton ? .next : nil
    }

    public enum CardStep: String, Sendable, Equatable {
        case left, right, above, type
        case toField = "to-field"
    }

    /// A key while one of the card's buttons has the keys.
    public static func cardKey(key: String, command: Bool, control: Bool, option: Bool) -> CardStep? {
        if command || control || option { return nil }
        switch key {
        case "ArrowLeft": return .left
        case "ArrowRight": return .right
        case "ArrowUp": return .above
        case "ArrowDown", "Escape": return .toField
        default: return key != " " && (key.count == 1 || key == "Backspace") ? .type : nil
        }
    }

    /// "Step 1 of 3".
    public static func stepLine(_ walkthrough: Contract.Walkthrough) -> String {
        "Step \(walkthrough.number) of \(walkthrough.count)"
    }

    /// The card's second line.
    public static func cardLine(_ walkthrough: Contract.Walkthrough) -> String {
        "\(stepLine(walkthrough)) · \(walkthrough.detail)"
    }

    /// Said to VoiceOver as a step's page shows.
    public static func announcement(_ walkthrough: Contract.Walkthrough) -> String {
        "\(stepLine(walkthrough)): \(walkthrough.title)"
    }

    /// Said as one of the things to try is done; nil with none done.
    public static func progress(_ tries: [Contract.WalkTryRow]) -> String? {
        let done = tries.filter(\.done)
        guard let last = done.last else { return nil }
        return "\(last.title): done. \(done.count) of \(tries.count)."
    }

    public static let hotkeyLabel = "Hotkey"
    public static let recordingWords = "Press keys…"
    public static let recordNote = "Click to record another."
    public static let recordingNote = "Press the new hotkey, with ⌘, ⌃ or ⌥. Esc cancels."
    public static let allowed = "Allowed"
    public static let openSettings = "Open System Settings"

    /// Said when the hotkey chosen wasn't taken: the one that still works.
    public static func refused(_ rejected: String, stillWorks hotkey: String) -> String {
        "\(HotkeyCombo.display(rejected)) is in use by another app, or macOS refused it. \(HotkeyCombo.display(hotkey)) still works."
    }
}

/// The Launcher Keys page (⌘/): every key this launcher answers, by
/// group, from the reference's own list (keys.ts), drawn as a page the
/// launcher makes itself.
public enum LauncherKeys {
    /// Rows of the reference's list for what this launcher doesn't do yet
    /// (choosing and holding several files, runs under way, pinning and
    /// deleting by key): left out, so the page lists only keys that answer.
    public static let notHere: Set<String> = [
        "choose-files", "add-files", "files-→", "files-⇧↓-⇧↑", "files-⌘C", "repeat", "cancel", "runs-⇥",
        "rows-⌘⇧P", "rows-⌃X",
    ]

    /// The page: each group's keys in a list, the ⌃ sets with whether they
    /// are on at its side. `all`: with the rows this launcher leaves out,
    /// as the reference draws it.
    public static func view(sets: Contract.MoveKeys, all: Bool = false) -> Contract.DetailView {
        func on(_ set: String) -> Bool { set == "ctrlNP" ? sets.ctrlNP : sets.ctrlJK }
        let rows = LauncherKeysTable.rows.filter { all || !notHere.contains($0.id) }
        let markdown = LauncherKeysTable.groups.compactMap { group -> String? in
            let lines = rows.filter { $0.group == group.id }.map { row -> String in
                let keys = row.chords.map { "**\($0)**" }.joined(separator: " or ")
                let off = row.set.map { on($0) ? "" : " (off: Settings › Launcher)" } ?? ""
                return "- \(keys) \(row.does)\(off)"
            }
            guard all || !lines.isEmpty else { return nil }
            return "## \(group.title)\n\n\(lines.joined(separator: "\n"))"
        }.joined(separator: "\n\n")
        return Contract.DetailView(
            title: LauncherKeysTable.title, markdown: markdown,
            metadata: LauncherKeysTable.sets.map {
                Contract.ItemDetailMetadata(label: $0.title, value: on($0.id) ? "On" : "Off")
            })
    }
}
