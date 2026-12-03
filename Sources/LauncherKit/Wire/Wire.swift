import Foundation

/// The core's wire, as its `shared/core/wire.ts` defines it: frames carrying
/// JSON-RPC 2.0 messages, and the checks every message passes before
/// anything acts on it.
public enum Wire {
    /// The JSON-RPC version every message names.
    public static let jsonrpc = "2.0"
    /// The bytes before each body: a 4-byte big-endian length, then the kind.
    public static let headerBytes = 5
    /// How deeply a JSON body may nest arrays and objects.
    public static let maxJSONDepth = 64
    /// The longest method name.
    public static let maxMethodLength = 64

    /// The largest body of each kind.
    public static func limit(_ kind: FrameKind) -> Int {
        switch kind {
        case .json: 1024 * 1024
        case .binary: 16 * 1024 * 1024
        }
    }

    /// Whether a method name is one the wire carries: short dotted words of
    /// letters, each starting lower case (`hello`, `launcher.search`).
    public static func isMethodName(_ name: String) -> Bool {
        guard name.utf8.count <= maxMethodLength else { return false }
        var wordStart = true
        for c in name.utf8 {
            switch c {
            case UInt8(ascii: "a")...UInt8(ascii: "z"):
                wordStart = false
            case UInt8(ascii: "A")...UInt8(ascii: "Z"):
                if wordStart { return false }
            case UInt8(ascii: "."):
                if wordStart { return false }
                wordStart = true
            default:
                return false
            }
        }
        return !wordStart
    }

    /// Whether a JSON text nests arrays and objects no deeper than `max`,
    /// counting brackets outside strings in one pass, as the core does
    /// before parsing.
    public static func jsonDepthWithin(_ text: [UInt8], _ max: Int) -> Bool {
        var depth = 0
        var inString = false
        var i = 0
        while i < text.count {
            let c = text[i]
            if inString {
                if c == 0x5C { i += 1 } else if c == 0x22 { inString = false }
            } else if c == 0x22 {
                inString = true
            } else if c == 0x5B || c == 0x7B {
                depth += 1
                if depth > max { return false }
            } else if c == 0x5D || c == 0x7D {
                depth -= 1
            }
            i += 1
        }
        return true
    }

    public static func jsonDepthWithin(_ text: String, _ max: Int) -> Bool {
        jsonDepthWithin(Array(text.utf8), max)
    }
}

/// What a frame's body holds.
public enum FrameKind: UInt8, Sendable {
    case json = 0
    case binary = 1
}

/// JSON-RPC error codes the core answers with.
public enum ErrorCode {
    /// The request isn't a request the core can read.
    public static let invalid = -32600
    /// No such method, or not in this core's version.
    public static let noMethod = -32601
    /// The method exists, but its params don't fit.
    public static let badParams = -32602
    /// The work was tried and didn't succeed.
    public static let failed = -32000
    /// The connection hasn't said who it is, or wasn't believed.
    public static let unauthenticated = -32001
    /// The connection may not call this method.
    public static let forbidden = -32003
    /// Too many calls, too quickly.
    public static let rateLimited = -32004
}

/// Why a frame or a message was refused; the names are the core's.
public enum WireFault: String, Sendable, Equatable {
    /// A frame longer than its kind's limit.
    case tooLarge = "too-large"
    /// A frame of a kind this side never reads.
    case badKind = "bad-kind"
    /// A body that isn't UTF-8 JSON, or nests too deeply.
    case badJSON = "bad-json"
    /// JSON that isn't a message of the wire's shape.
    case badMessage = "bad-message"
    /// A message this side is never sent.
    case unexpectedMessage = "unexpected-message"
    /// A binary frame with no answer waiting for its bytes.
    case unexpectedBinary = "unexpected-binary"
    /// Something other than the binary frame an answer said would follow.
    case missingBinary = "missing-binary"
}

/// A frame or message that breaks the wire's rules. Whoever reads one
/// closes the connection.
public struct WireError: Error, Equatable, Sendable, CustomStringConvertible {
    public let fault: WireFault
    public let message: String

    public init(_ fault: WireFault, _ message: String) {
        self.fault = fault
        self.message = message
    }

    public var description: String { "\(fault.rawValue): \(message)" }
}

/// An error as the core answers with it. `data` may hold `category`,
/// `action` and `toolkit` (text), and fields a newer core adds.
public struct CoreError: Error, Sendable, Hashable {
    public let code: Int
    /// Words for a person.
    public let message: String
    public let data: JSONObject?

    public init(code: Int, message: String, data: JSONObject? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    public var category: String? { data?["category"]?.stringValue }
    public var action: String? { data?["action"]?.stringValue }
    public var toolkit: String? { data?["toolkit"]?.stringValue }

    var json: JSONValue {
        var object: JSONObject = ["code": .number(Double(code)), "message": .string(message)]
        if let data { object["data"] = .object(data) }
        return .object(object)
    }
}

/// A call that expects an answer with the same id.
public struct WireRequest: Sendable, Hashable {
    public let id: Int
    public let method: String
    /// An object or a list, when present.
    public let params: JSONValue?

    public init(id: Int, method: String, params: JSONValue? = nil) {
        self.id = id
        self.method = method
        self.params = params
    }
}

/// A message that expects no answer: `cancel`, `event`.
public struct WireNotification: Sendable, Hashable {
    public let method: String
    public let params: JSONValue?

    public init(method: String, params: JSONValue? = nil) {
        self.method = method
        self.params = params
    }
}

/// The answer to one request.
public struct WireResponse: Sendable, Hashable {
    public enum Outcome: Sendable, Hashable {
        case result(JSONValue)
        case error(CoreError)
    }

    public let id: Int
    public let outcome: Outcome

    public init(id: Int, result: JSONValue) {
        self.id = id
        outcome = .result(result)
    }

    public init(id: Int, error: CoreError) {
        self.id = id
        outcome = .error(error)
    }

    /// Whether one binary frame follows it: a successful result that is an
    /// object holding `binary: true`.
    public var announcesBinary: Bool {
        guard case .result(.object(let object)) = outcome else { return false }
        return object["binary"] == .bool(true)
    }
}

/// One message, of the kind its shape says.
public enum WireMessage: Sendable, Hashable {
    case request(WireRequest)
    case notification(WireNotification)
    case response(WireResponse)

    /// The message as JSON, in the order the core writes its fields.
    public var json: JSONValue {
        var object: JSONObject = ["jsonrpc": .string(Wire.jsonrpc)]
        switch self {
        case .request(let request):
            object["id"] = .number(Double(request.id))
            object["method"] = .string(request.method)
            if let params = request.params { object["params"] = params }
        case .notification(let notification):
            object["method"] = .string(notification.method)
            if let params = notification.params { object["params"] = params }
        case .response(let response):
            object["id"] = .number(Double(response.id))
            switch response.outcome {
            case .result(let result): object["result"] = result
            case .error(let error): object["error"] = error.json
            }
        }
        return .object(object)
    }

    /// Checks that a JSON value is one JSON-RPC message of the wire's shape,
    /// and says which kind, refusing as the core's `parseMessage` refuses:
    /// batches, a null id, unknown keys, a bad method name, an answer with
    /// both or neither of result and error. Params and results are not
    /// looked inside.
    public static func parse(_ value: JSONValue) throws(WireError) -> WireMessage {
        func refuse(_ message: String) -> WireError { WireError(.badMessage, message) }

        guard case .object(let object) = value else { throw refuse("A message must be a JSON object.") }
        guard object["jsonrpc"] == .string(Wire.jsonrpc) else { throw refuse("A message must be JSON-RPC 2.0.") }

        if let method = object["method"] {
            guard case .string(let name) = method, Wire.isMethodName(name) else {
                throw refuse("A method name must be short dotted words.")
            }
            let params = object["params"]
            if let params {
                switch params {
                case .object, .array: break
                default: throw refuse("Params must be an object or a list.")
                }
            }
            if let id = object["id"] {
                guard object.onlyKeys(["jsonrpc", "id", "method", "params"]) else {
                    throw refuse("A request has an unknown field.")
                }
                guard let id = id.safeInteger else { throw refuse("A request id must be a whole number.") }
                return .request(WireRequest(id: id, method: name, params: params))
            }
            guard object.onlyKeys(["jsonrpc", "method", "params"]) else {
                throw refuse("A notification has an unknown field.")
            }
            return .notification(WireNotification(method: name, params: params))
        }

        guard let idValue = object["id"] else { throw refuse("A message needs a method or an id.") }
        guard let id = idValue.safeInteger else { throw refuse("An answer id must be a whole number.") }
        let result = object["result"]
        let error = object["error"]
        if (result == nil) == (error == nil) { throw refuse("An answer needs either a result or an error.") }
        guard object.onlyKeys(["jsonrpc", "id", result != nil ? "result" : "error"]) else {
            throw refuse("An answer has an unknown field.")
        }
        if let result { return .response(WireResponse(id: id, result: result)) }

        guard case .object(let fields) = error!, fields.onlyKeys(["code", "message", "data"]) else {
            throw refuse("An error must have only a code, a message and data.")
        }
        guard let code = fields["code"]?.safeInteger else { throw refuse("An error needs a whole-number code.") }
        guard case .string(let words) = fields["message"] else { throw refuse("An error needs a message.") }
        var data: JSONObject?
        if let dataValue = fields["data"] {
            // Fields beyond these three are let through, for a newer core.
            guard case .object(let object) = dataValue else { throw refuse("Error data must be an object.") }
            for key in ["category", "action", "toolkit"] {
                if let field = object[key], field.stringValue == nil { throw refuse("Error data fields must be text.") }
            }
            data = object
        }
        return .response(WireResponse(id: id, error: CoreError(code: code, message: words, data: data)))
    }
}
