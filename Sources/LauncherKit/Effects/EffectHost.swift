import Foundation

/// Something the core asks the launcher to do on screen: `Contract.Effect`,
/// as core release 1.4.0 names them. They come with a run's answer
/// (`launcher.run`'s `effects`, carried out in order) and, for work the core
/// started itself (an item's hotkey, a timer, the menu bar), in a
/// `launcher:screen` request of their own, answered `launcher.carriedOut`.
/// The core decides every one of them; the launcher carries them out as
/// given and decides nothing.
public typealias Effect = Contract.Effect

/// What carries effects out on screen: the app's (AppKit, macOS's own
/// services), or a test's. Each does exactly what it is given.
@MainActor
public protocol EffectHost: AnyObject {
    /// Hides the panel (and resets it, as every hide does).
    func hidePanel()
    /// Shows the panel.
    func showPanel()
    /// The panel stays up though it loses the keys, until it next hides.
    func keepOpen()
    /// Opens a URL or a file, with `app` (a path, or a bundle id) if given,
    /// what is opened coming to the front; throws why it couldn't.
    func open(_ open: Contract.EffectOpen) async throws
    /// Shows the files in Finder, selected, with Finder in front.
    func reveal(_ paths: [String]) async throws
    /// Puts text or files on the clipboard.
    func copy(_ copy: Contract.EffectCopy) throws
    /// Pastes into the app that was in front, the panel hidden first and
    /// the clipboard put back after, then ← `cursorBack` times; false if it
    /// couldn't (the clipboard then as it was).
    func paste(_ paste: Contract.EffectPaste) async -> Bool
    /// Previews the file over the panel, or closes the preview that is up.
    func quickLook(_ path: String) throws
    /// A page of Offlane's main window: Offlane comes to the front.
    func openPage(_ request: Contract.OpenRequest) async throws
    /// Begins dragging the files out of the panel if the pointer is still
    /// down; whether it began.
    func dragOut(_ paths: [String]) -> Bool
    /// Replaces a keyword just typed in the app in front with its snippet:
    /// ⌫ `erase` times, the snippet pasted through the clipboard (put back
    /// after), the delimiter typed again and ← `cursorBack` times; whether
    /// it was pasted. The panel has no part in it.
    func expand(_ expand: Contract.EffectExpand) async -> Bool
    /// Offers the files to be sent by AirDrop.
    func airDrop(_ paths: [String]) async throws
    /// The system's alert sound.
    func beep()
    /// One of the screen's short sounds (listening begun or ended).
    func sound(_ sound: Contract.LauncherSound)
    /// A short note by the menu bar icon.
    func menuBarNote(_ text: String)
}

/// Why an effect couldn't be carried out, said as the panel's note.
public struct EffectError: Error, Sendable, Equatable, CustomStringConvertible {
    public var description: String

    public init(_ description: String) { self.description = description }
}

extension Contract.Effect {
    /// Read from the core's JSON: one that isn't an effect this launcher
    /// knows is kept as it came, noted once.
    public init(_ value: JSONValue) {
        self = (try? value.decode(Contract.Effect.self)) ?? .unknown(value)
    }

    /// As the core writes it.
    public var json: JSONValue { (try? JSONValue(encoding: self)) ?? .null }
}

extension Contract.RunResult {
    /// Whether the panel hides once it is done.
    public var hides: Bool {
        if case .done(let done) = self { return done.hide }
        return false
    }
}

extension Contract.RunAnswer {
    /// A finished run with these effects.
    public static func done(_ effects: [Effect] = [], hide: Bool, toast: String? = nil) -> Contract.RunAnswer {
        Contract.RunAnswer(value: .done(Contract.RunDone(hide: hide, toast: toast)), effects: effects)
    }
}
