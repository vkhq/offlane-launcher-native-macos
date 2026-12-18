import Foundation

#if canImport(os)
import os
#endif

/// A dev build's timing of each query, off unless asked for: with
/// `OFFLANE_TRACE=launcher` in the launcher's environment, or
/// `defaults write app.offlane.launcher OfflaneTrace launcher`, each query
/// writes one line, `launcher-trace ` and one JSON object:
///
///     {"side":"native","id":"1a2b3c4d","q":"saf","at":1765450000123,
///      "ms":{"toSocket":0.4,"answered":5.2,"fromSocket":6.1,"laidOut":9.8}}
///
/// `at` is when the key that made the query went down (epoch ms); each
/// point is in ms after it, to 0.1: the request written to the socket, its
/// answer read off it, then decoded, the panel laid out with the new rows. `id` goes
/// to the core with the request (`traceId`), so its own line can be put
/// beside this one. A query superseded before it is shown writes the
/// points it reached. The clock and where lines go are given, so tests
/// time it by hand.
@MainActor
public final class LauncherTrace {
    /// The points a query passes, in order.
    public enum Point: String, CaseIterable, Sendable {
        /// `answered`: the core's answer read off the socket, before it is
        /// decoded (`fromSocket`).
        case toSocket, answered, fromSocket, laidOut
    }

    /// One query's timing.
    public struct Record: Sendable, Equatable {
        public let id: String
        public let query: String
        /// Epoch ms of the key's input event.
        public let at: Double
        /// Epoch ms of each point reached.
        public var reached: [Point: Double] = [:]

        public init(id: String, query: String, at: Double, reached: [Point: Double] = [:]) {
            self.id = id
            self.query = query
            self.at = at
            self.reached = reached
        }

        /// The line written for it.
        public var line: String {
            var points: [String] = []
            for point in Point.allCases {
                guard let time = reached[point] else { continue }
                points.append("\"\(point.rawValue)\":\(LauncherTrace.tenths(time - at))")
            }
            return LauncherTrace.prefix
                + "{\"side\":\"native\",\"id\":\"\(id)\",\"q\":\(LauncherTrace.quoted(query)),"
                + "\"at\":\(LauncherTrace.whole(at)),\"ms\":{\(points.joined(separator: ","))}}"
        }
    }

    /// What starts each line.
    public nonisolated static let prefix = "launcher-trace "
    /// The value of `OFFLANE_TRACE` or the `OfflaneTrace` default that
    /// turns it on.
    public nonisolated static let side = "launcher"
    public nonisolated static let environmentKey = "OFFLANE_TRACE"
    public nonisolated static let defaultsKey = "OfflaneTrace"
    /// The unified log's category for its lines.
    public nonisolated static let category = "trace"

    /// Epoch ms, now. Read off the main actor too (where an answer is
    /// read), so a point's time isn't the hop's.
    public nonisolated let clock: @Sendable () -> Double
    private let sink: (String) -> Void
    private let makeId: () -> String
    /// The query not written yet, with the points stamped off the main
    /// actor so far.
    public var open: Record? {
        guard var record = opened else { return nil }
        for (point, time) in stamps.points(for: record.id) where record.reached[point] == nil {
            record.reached[point] = time
        }
        return record
    }
    private var opened: Record?
    /// Points reached off the main actor (the request written, its answer
    /// read), kept for the open query.
    private let stamps = Stamps()

    /// The points of the open query stamped from any thread.
    private final class Stamps: @unchecked Sendable {
        private let lock = NSLock()
        private var id: String?
        private var points: [Point: Double] = [:]

        func open(_ id: String?) {
            lock.withLock {
                self.id = id
                points = [:]
            }
        }

        func stamp(_ point: Point, id: String, time: Double) {
            lock.withLock {
                guard self.id == id, points[point] == nil else { return }
                points[point] = time
            }
        }

        func points(for id: String) -> [Point: Double] {
            lock.withLock { self.id == id ? points : [:] }
        }
    }

    public init(
        clock: @escaping @Sendable () -> Double = LauncherTrace.epochMs,
        sink: @escaping (String) -> Void = LauncherTrace.unifiedLog,
        makeId: @escaping () -> String = LauncherTrace.randomId
    ) {
        self.clock = clock
        self.sink = sink
        self.makeId = makeId
    }

    /// The trace, when asked for in `environment` or the `OfflaneTrace`
    /// default (`defaults`); nil, off.
    public static func ifAsked(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: String? = UserDefaults.standard.string(forKey: LauncherTrace.defaultsKey)
    ) -> LauncherTrace? {
        isAsked(environment[environmentKey]) || isAsked(defaults) ? LauncherTrace() : nil
    }

    /// Whether a setting's value asks for the launcher's trace (`launcher`,
    /// or a list with it, as `core,launcher`).
    public nonisolated static func isAsked(_ value: String?) -> Bool {
        guard let value else { return false }
        return value.split(whereSeparator: { $0 == "," || $0 == " " })
            .contains { $0.lowercased() == side }
    }

    /// A query starts, typed with the key that went down at `at` (epoch
    /// ms; nil, now). The query still open is written as it got. Its id.
    public func begin(_ query: String, at: Double? = nil) -> String {
        flush()
        let id = makeId()
        opened = Record(id: id, query: query, at: at ?? clock())
        stamps.open(id)
        return id
    }

    /// Query `id` reached `point` now, by this trace's clock: from any
    /// thread, without waiting for the main actor (where the request is
    /// written and its answer read). Nothing for a query no longer open.
    public nonisolated func stamp(_ point: Point, id: String) {
        stamps.stamp(point, id: id, time: clock())
    }

    /// Query `id` reached `point` at `time` (epoch ms; nil, now). Nothing
    /// for a query already written, or a point it reached already.
    public func reached(_ point: Point, id: String, time: Double? = nil) {
        guard opened?.id == id, open?.reached[point] == nil else { return }
        opened?.reached[point] = time ?? clock()
    }

    /// The query whose answer is in, still to be laid out; nil, none.
    public var awaitingLayout: String? {
        guard let open, open.reached[.fromSocket] != nil, open.reached[.laidOut] == nil else { return nil }
        return open.id
    }

    /// The panel was laid out with query `id`'s rows: its line is written.
    public func laidOut(id: String, time: Double? = nil) {
        guard opened?.id == id else { return }
        reached(.laidOut, id: id, time: time)
        flush()
    }

    /// A new id, as each line has one.
    func newId() -> String { makeId() }

    /// Writes a whole line, the prefix first.
    func writeLine(_ object: String) { sink(Self.prefix + object) }

    /// The search stopped (the panel hid): the query still open is
    /// written as it got.
    public func flush() {
        guard let record = open else { return }
        opened = nil
        stamps.open(nil)
        sink(record.line)
    }

    // MARK: Formatting

    /// `value` to the nearest 0.1, always with its one decimal.
    nonisolated static func tenths(_ value: Double) -> String {
        let tenths = (value * 10).rounded()
        let sign = tenths < 0 ? "-" : ""
        let magnitude = Int64(abs(tenths))
        return "\(sign)\(magnitude / 10).\(magnitude % 10)"
    }

    /// `value` to the nearest whole number.
    nonisolated static func whole(_ value: Double) -> String {
        String(Int64(value.rounded()))
    }

    /// `text` as a JSON string.
    nonisolated static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value == 0x2028 || scalar.value == 0x2029 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    // MARK: Defaults

    /// Epoch ms by the wall clock.
    public nonisolated static let epochMs: @Sendable () -> Double = { Date().timeIntervalSince1970 * 1000 }

    /// Eight lowercase hex digits, at random.
    public nonisolated static func randomId() -> String {
        let value = UInt32.random(in: 0...UInt32.max)
        let hex = String(value, radix: 16)
        return String(repeating: "0", count: 8 - hex.count) + hex
    }

    #if canImport(os)
    private nonisolated static let logger = Logger(subsystem: ContractLog.subsystem, category: category)
    #endif

    /// Writes a line to the unified log (subsystem `app.offlane.launcher`,
    /// category `trace`), in full: the trace is a dev build's, asked for.
    public nonisolated static func unifiedLog(_ line: String) {
        #if canImport(os)
        logger.notice("\(line, privacy: .public)")
        #else
        FileHandle.standardError.write(Data((line + "\n").utf8))
        #endif
    }

    /// Epoch ms of an input event stamped `eventUptime` seconds after the
    /// system started (as `NSEvent.timestamp` is), by the wall clock now.
    public nonisolated static func inputAt(
        uptime eventUptime: TimeInterval, uptimeNow: TimeInterval = ProcessInfo.processInfo.systemUptime,
        epochNow: Double = epochMs()
    ) -> Double {
        epochNow - (uptimeNow - eventUptime) * 1000
    }
}
