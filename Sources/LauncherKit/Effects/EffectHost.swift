import Foundation

/// What carries effects out on screen: the app's (AppKit, macOS's own
/// services), or a test's. Each does exactly what it is given; the driver
/// takes them in order and asks the core what comes after a choice.
@MainActor
public protocol EffectHost: AnyObject {
    /// Hides the panel (and resets it, as every hide does).
    func hidePanel()
    /// Opens it, the app opened coming to the front; throws why it couldn't.
    func open(_ open: Effect.Open) async throws
    /// Shows the files in Finder, selected, with Finder in front.
    func reveal(_ paths: [String]) async throws
    func copy(_ copy: Effect.Copy) throws
    /// Pastes into the app that was in front; false if it couldn't (the
    /// clipboard then as it was).
    func paste(_ paste: Effect.Paste) async -> Bool
    /// Previews the file over the panel, or closes the preview that is up.
    func quickLook(_ path: String) throws
    /// Has the person choose an app; nil if they don't.
    func chooseApp(_ choose: Effect.Choose) async -> LauncherAnswers.Chosen.App?
    /// Has the person choose a folder; nil if they don't.
    func chooseFolder(_ choose: Effect.Choose) async -> String?
    /// What is selected in the app in front (the panel already hidden);
    /// nil for nothing, or if it can't be told.
    func selectedText() async -> String?
    /// Begins dragging the files out of the panel if the pointer is still
    /// down; whether it began.
    func dragOut(_ paths: [String]) -> Bool
}

/// Why an effect couldn't be carried out, said as the panel's note.
public struct EffectError: Error, Sendable, Equatable, CustomStringConvertible {
    public var description: String

    public init(_ description: String) { self.description = description }
}
