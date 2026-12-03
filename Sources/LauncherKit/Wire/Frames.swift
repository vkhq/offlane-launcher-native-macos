import Foundation

/// One whole frame.
public struct Frame: Sendable, Hashable {
    public let kind: FrameKind
    public let body: [UInt8]

    public init(kind: FrameKind, body: [UInt8]) {
        self.kind = kind
        self.body = body
    }
}

/// Splits a byte stream into frames however it arrives: a frame split over
/// many chunks, or many in one. A header asking for a body over its kind's
/// limit, or of a kind this reader doesn't take, is refused the moment the
/// header is complete, so nothing of that body is kept. After its first
/// error it refuses every call: the connection closes anyway.
public struct FrameDecoder: Sendable {
    private let kinds: Set<FrameKind>
    private var header: [UInt8] = []
    private var kind: FrameKind = .json
    private var length = 0
    private var body: [UInt8] = []
    private var broken: WireError?

    public init(kinds: Set<FrameKind>) {
        self.kinds = kinds
        header.reserveCapacity(Wire.headerBytes)
    }

    /// Takes the next chunk and gives every frame it completes. A chunk
    /// holding a bad frame gives nothing, as in the core.
    public mutating func push(_ chunk: some Collection<UInt8>) throws(WireError) -> [Frame] {
        if let broken { throw broken }
        var frames: [Frame] = []
        var at = chunk.startIndex
        while at != chunk.endIndex {
            if header.count < Wire.headerBytes {
                while header.count < Wire.headerBytes, at != chunk.endIndex {
                    header.append(chunk[at])
                    at = chunk.index(after: at)
                }
                if header.count < Wire.headerBytes { break }
                do throws(WireError) {
                    try startBody()
                } catch {
                    broken = error
                    throw error
                }
            }
            let want = length - body.count
            if want > 0 {
                let end = chunk.index(at, offsetBy: want, limitedBy: chunk.endIndex) ?? chunk.endIndex
                body.append(contentsOf: chunk[at..<end])
                at = end
            }
            if body.count == length { frames.append(finish()) }
        }
        return frames
    }

    private mutating func startBody() throws(WireError) {
        let size = Int(header[0]) << 24 | Int(header[1]) << 16 | Int(header[2]) << 8 | Int(header[3])
        guard let kind = FrameKind(rawValue: header[4]), kinds.contains(kind) else {
            throw WireError(.badKind, "A frame of a kind not read here came.")
        }
        guard size <= Wire.limit(kind) else { throw WireError(.tooLarge, "A frame was too large.") }
        self.kind = kind
        length = size
    }

    private mutating func finish() -> Frame {
        let frame = Frame(kind: kind, body: body)
        header.removeAll(keepingCapacity: true)
        length = 0
        body = []
        return frame
    }
}

/// Which end is reading. The core reads requests and notifications; a
/// client reads answers and notifications, and the one binary frame straight
/// after each answer that announces it.
public enum WireSide: Sendable {
    case core
    case client
}

/// A message or binary result, as a reader hands it on.
public enum Incoming: Sendable, Hashable {
    case request(WireRequest)
    case notification(WireNotification)
    case response(WireResponse)
    /// The bytes of the answer with this id, which said they would follow.
    case binary(id: Int, bytes: [UInt8])
}

/// Reads one connection's messages for one side: frames, then JSON, then the
/// message's shape, then whether this side is ever sent that kind, then the
/// pairing of binary frames with the answers that announce them. Finished
/// after its first error.
public struct MessageReader: Sendable {
    private let side: WireSide
    private var frames: FrameDecoder
    private var awaiting: Int?
    private var broken: WireError?

    public init(side: WireSide) {
        self.side = side
        frames = FrameDecoder(kinds: side == .core ? [.json] : [.json, .binary])
    }

    public mutating func push(_ chunk: some Collection<UInt8>) throws(WireError) -> [Incoming] {
        if let broken { throw broken }
        do throws(WireError) {
            var out: [Incoming] = []
            for frame in try frames.push(chunk) { out.append(try read(frame)) }
            return out
        } catch {
            broken = error
            throw error
        }
    }

    private mutating func read(_ frame: Frame) throws(WireError) -> Incoming {
        if frame.kind == .binary {
            guard let id = awaiting else {
                throw WireError(.unexpectedBinary, "Binary data came with no answer waiting for it.")
            }
            awaiting = nil
            return .binary(id: id, bytes: frame.body)
        }
        if awaiting != nil {
            throw WireError(.missingBinary, "Binary data an answer promised did not follow it.")
        }
        let message = try WireMessage.parse(try WireCodec.parseJSONBody(frame.body))
        switch (side, message) {
        case (.core, .request(let request)): return .request(request)
        case (_, .notification(let notification)): return .notification(notification)
        case (.client, .response(let response)):
            if response.announcesBinary { awaiting = response.id }
            return .response(response)
        case (.core, .response): throw WireError(.unexpectedMessage, "A response came where none is expected.")
        case (.client, .request): throw WireError(.unexpectedMessage, "A request came where none is expected.")
        }
    }
}

/// Bodies read, and messages written, as the core's `frames.ts` does.
public enum WireCodec {
    /// One JSON frame's body as a value: UTF-8 checked strictly (a leading
    /// byte order mark is dropped, as the core's decoder drops it), nesting
    /// counted, then parsed.
    public static func parseJSONBody(_ body: [UInt8]) throws(WireError) -> JSONValue {
        var bytes = body
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { bytes.removeFirst(3) }
        guard UTF8Check.isValid(bytes) else { throw WireError(.badJSON, "A message was not UTF-8 text.") }
        guard Wire.jsonDepthWithin(bytes, Wire.maxJSONDepth) else {
            throw WireError(.badJSON, "A message nested too deeply.")
        }
        do {
            return try JSONText.parse(bytes)
        } catch {
            throw WireError(.badJSON, "A message was not valid JSON.")
        }
    }

    /// One frame's bytes: header, then body. Refuses a body over its limit.
    public static func encodeFrame(_ kind: FrameKind, _ body: [UInt8]) throws(WireError) -> [UInt8] {
        guard body.count <= Wire.limit(kind) else { throw WireError(.tooLarge, "A frame was too large to send.") }
        let n = UInt32(body.count)
        var frame: [UInt8] = [UInt8(n >> 24), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF), kind.rawValue]
        frame.reserveCapacity(Wire.headerBytes + body.count)
        frame.append(contentsOf: body)
        return frame
    }

    /// One message as a JSON frame, checked by the rules a reader applies,
    /// so this end never sends what the other would refuse.
    public static func encode(_ message: WireMessage) throws(WireError) -> [UInt8] {
        let json = message.json
        _ = try WireMessage.parse(json)
        return try encodeFrame(.json, JSONText.write(json))
    }

    /// A message given as JSON (in the order to write it), checked first.
    public static func encode(json: JSONValue) throws(WireError) -> [UInt8] {
        _ = try WireMessage.parse(json)
        return try encodeFrame(.json, JSONText.write(json))
    }

    /// The binary frame that follows an answer announcing `binary: true`.
    public static func encodeBinary(_ bytes: [UInt8]) throws(WireError) -> [UInt8] {
        try encodeFrame(.binary, bytes)
    }
}
