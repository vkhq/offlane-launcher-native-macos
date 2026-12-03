import Foundation

/// What the panel says in place of its rows while there is no core to ask:
/// plainly, and with a way to open Offlane when that is what would help.
/// The words are the launcher's own until the core's plan fixes them.
public struct AwayNotice: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The first connection is being made: nothing to do but wait.
        case connecting
        /// Offlane isn't answering (not running, or gone).
        case notRunning
        /// Something answered that isn't Offlane, or Offlane refused it.
        case refused
        /// Opening Offlane was asked for and it couldn't be found.
        case notFound
    }

    public var kind: Kind
    public var title: String
    public var detail: String?
    /// Whether it offers Open Offlane (as a button, and on ↵).
    public var offersOpen: Bool

    public static let openTitle = "Open Offlane"

    public init(kind: Kind) {
        self.kind = kind
        switch kind {
        case .connecting:
            title = "Connecting to Offlane…"
            detail = nil
            offersOpen = false
        case .notRunning:
            title = "Offlane isn’t running"
            detail = "The launcher searches through Offlane. Open it, and the launcher connects by itself."
            offersOpen = true
        case .refused:
            title = "Can’t connect to Offlane"
            detail = "Something other than Offlane answered, or Offlane didn’t accept this launcher. Opening Offlane again may help."
            offersOpen = true
        case .notFound:
            title = "Offlane isn’t installed here"
            detail = "Install Offlane, then open it: the launcher connects by itself."
            offersOpen = false
        }
    }

    /// What to say for how the connection is; nil once connected.
    public static func forStatus(_ status: CoreConnection.Status) -> AwayNotice? {
        switch status {
        case .connected: nil
        case .connecting: AwayNotice(kind: .connecting)
        case .reconnecting, .stopped: AwayNotice(kind: .notRunning)
        case .refused: AwayNotice(kind: .refused)
        }
    }
}
