import Foundation

/// Two more of the dev build's lines, in the same form as a query's
/// (`LauncherTrace`), each with `what` saying what it times:
///
/// - **a moment**: a key that opens ⌘K on a row (`"what":"actions"`), opens
///   a view (`"view"`), or goes back from one, or from ⌘K, with Esc
///   (`"back"`), to the first frame that shows it: `at` is when the key
///   went down, `ms.firstFrame` the frame committed after it; `q` is the
///   query as typed, `of` what opened or closed (the view's title, `⌘K`).
///
///       {"side":"native","id":"1a2b3c4d","q":"","what":"view","of":"Clipboard History",
///        "at":1765450000123,"ms":{"firstFrame":41.2}}
///
/// - **a scroll**: the person scrolling a list, from the first scroll
///   event until it has been still a moment, with the display link's
///   frames over it: `frames.drawn` the frames the link fired for while
///   scrolling, `frames.dropped` those it skipped (a frame that came late
///   by n periods drops n − 1); `ms.scrolled` from the first scroll event
///   to the last frame, `rows` the list's rows.
///
///       {"side":"native","id":"00ff00ee","q":"f ","what":"scroll","rows":500,
///        "at":1765450000123,"ms":{"scrolled":2140.0},"frames":{"drawn":256,"dropped":3}}
extension LauncherTrace {
    /// What a moment's line is of.
    public enum Moment: String, Sendable {
        case actions, view, back
    }

    /// A moment: the key that went down at `at` (epoch ms) to the first
    /// frame at `frame` (epoch ms; nil, now). Written at once; the query
    /// still open is left as it is.
    public func moment(_ what: Moment, of name: String, query: String, at: Double, frame: Double? = nil) {
        let firstFrame = (frame ?? clock()) - at
        writeLine(
            "{\"side\":\"native\",\"id\":\"\(newId())\",\"q\":\(Self.quoted(query)),"
                + "\"what\":\"\(what.rawValue)\",\"of\":\(Self.quoted(name)),"
                + "\"at\":\(Self.whole(at)),\"ms\":{\"firstFrame\":\(Self.tenths(firstFrame))}}")
    }

    /// A scroll of a list of `rows` rows that began at `at` and whose last
    /// frame was at `end` (epoch ms), with its frames.
    public func scrolled(query: String, rows: Int, at: Double, end: Double, frames: FrameTally) {
        writeLine(
            "{\"side\":\"native\",\"id\":\"\(newId())\",\"q\":\(Self.quoted(query)),"
                + "\"what\":\"scroll\",\"rows\":\(rows),"
                + "\"at\":\(Self.whole(at)),\"ms\":{\"scrolled\":\(Self.tenths(end - at))},"
                + "\"frames\":{\"drawn\":\(frames.drawn),\"dropped\":\(frames.dropped)}}")
    }
}

/// The frames a display link fired for, counted as it fires: each fire
/// is a frame drawn, and a fire later than one period after the last
/// counts the frames between as dropped (the main thread was busy for
/// them).
public struct FrameTally: Sendable, Equatable {
    public private(set) var drawn = 0
    public private(set) var dropped = 0
    /// The last fire's time (ms).
    private var last: Double?

    public init() {}

    /// The link fired for the frame at `time`, the display's period being
    /// `period` (both in ms; `time` as the link stamps its frames).
    public mutating func frame(at time: Double, period: Double) {
        if let last, period > 0 {
            // A quarter period's slack: a link's stamps wobble.
            let periods = Int(((time - last) / period + 0.25).rounded(.down))
            if periods > 1 { dropped += periods - 1 }
        }
        drawn += 1
        last = time
    }
}
