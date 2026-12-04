import Foundation

/// Holds messages to the core's API schema (`Contract.schemaJSON`, the
/// release at `CORE_PIN`): what is wrong with one, as the core's own check
/// (`messageProblems` in its `scripts/api-schema.ts`) says it, in either
/// direction. The fake core checks every message it receives and sends, so
/// what it speaks is exactly the schema; the tests assert it found nothing.
///
/// The launcher's provisional methods and topics (`LauncherAnswers`), which
/// the schema doesn't have, are let through: a method the core doesn't have
/// is answered "no such method", and asking is allowed.
public struct SchemaCheck: Sendable {
    /// The schema, read once.
    public static let core: SchemaCheck = {
        do {
            return SchemaCheck(try JSONText.parse(Contract.schemaJSON))
        } catch {
            preconditionFailure("the generated schema doesn't parse: \(error)")
        }
    }()

    public let root: JSONObject
    private let defs: JSONObject

    public init(_ schema: JSONValue) {
        root = schema.objectValue ?? [:]
        defs = root["$defs"]?.objectValue ?? [:]
    }

    /// Topics and methods not in the schema that are still let through.
    public var provisionalMethods: Set<String> = LauncherAnswers.methods
    public var provisionalTopics: Set<String> = LauncherAnswers.topics

    /// A method's schema (`params`, `result`), or nil if the schema has none.
    public func method(_ name: String) -> JSONObject? {
        root["methods"]?.objectValue?[name]?.objectValue
    }

    /// What is wrong with `value` as `schema` describes it; none when it fits.
    public func validate(_ schema: JSONValue?, _ value: JSONValue, at: String = "") -> [String] {
        guard let schema = schema?.objectValue else { return [] }
        var problems: [String] = []
        let place = at.isEmpty ? "value" : at
        func wrong(_ what: String) { problems.append("\(place): \(what)") }
        if let ref = schema["$ref"]?.stringValue {
            let name = ref.replacingOccurrences(of: "#/$defs/", with: "")
            guard let target = defs[name] else { return ["\(at): no such type \(name)"] }
            return validate(target, value, at: at)
        }
        if let not = schema["not"], validate(not, value, at: at).isEmpty { wrong("not allowed") }
        if let constant = schema["const"], !Self.same(constant, value) {
            wrong("must be \(JSONText.string(constant))")
        }
        if let choices = schema["enum"]?.arrayValue, !choices.contains(where: { Self.same($0, value) }) {
            wrong("must be one of \(JSONText.string(.array(choices)))")
        }
        if let anyOf = schema["anyOf"]?.arrayValue, !anyOf.contains(where: { validate($0, value, at: at).isEmpty }) {
            wrong("fits none of the choices")
        }
        if let type = schema["type"]?.stringValue {
            let kind = Self.kind(value)
            let ok = kind == type || (type == "number" && kind == "integer")
            if !ok {
                wrong("must be \(type), not \(kind)")
                return problems
            }
        }
        if case .object(let object) = value {
            let properties = schema["properties"]?.objectValue ?? [:]
            for name in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where !object.has(name) {
                wrong("needs \(name)")
            }
            for (name, item) in object {
                if let known = properties[name] {
                    problems += validate(known, item, at: "\(at).\(name)")
                } else if schema["additionalProperties"] == .bool(false) {
                    wrong("has no \(name)")
                } else if case .object = schema["additionalProperties"] {
                    problems += validate(schema["additionalProperties"], item, at: "\(at).\(name)")
                }
            }
            if let most = schema["maxProperties"]?.safeInteger, object.count > most { wrong("has too many fields") }
        }
        if case .array(let items) = value {
            if let least = schema["minItems"]?.safeInteger, items.count < least { wrong("is too short") }
            if let most = schema["maxItems"]?.safeInteger, items.count > most { wrong("is too long") }
            let prefix = schema["prefixItems"]?.arrayValue ?? []
            for (index, item) in items.enumerated() {
                let each = index < prefix.count ? prefix[index] : schema["items"]
                if each == .bool(false) {
                    wrong("has no item \(index)")
                } else {
                    problems += validate(each, item, at: "\(at)[\(index)]")
                }
            }
        }
        return problems
    }

    /// What a client remembers while it reads: the method of each call made.
    public struct Conversation: Sendable {
        public var calls: [Int: String] = [:]
        public init() {}
    }

    private static let noParams: JSONValue = ["type": "object", "maxProperties": 0]

    /// What is wrong with one message from `client` or core, as the schema
    /// describes it. Requests are remembered in `seen`, so each answer is
    /// held to the result of the method it answers.
    public func problems(_ message: WireMessage, fromClient: Bool, seen: inout Conversation) -> [String] {
        let connection = root["connection"]?.objectValue ?? [:]
        func params(_ wanted: JSONValue?, _ given: JSONValue?, _ name: String) -> [String] {
            guard let given else {
                guard let wanted, wanted != Self.noParams else { return [] }
                return validate(wanted, .object([:]), at: name).isEmpty ? [] : ["\(name): needs params"]
            }
            return validate(wanted ?? Self.noParams, given, at: name)
        }
        switch message {
        case .request(let request):
            guard fromClient else { return ["the core makes no calls"] }
            seen.calls[request.id] = request.method
            if ["hello", "subscribe", "unsubscribe"].contains(request.method) {
                let wanted = connection[request.method]?.objectValue?["params"]
                return params(wanted, request.params, request.method)
            }
            guard let known = method(request.method) else { return [] }
            return params(known["params"], request.params, request.method)
        case .notification(let notification):
            if fromClient {
                if notification.method == Contract.Connection.cancelMethod {
                    return params(connection["cancel"]?.objectValue?["params"], notification.params, "cancel")
                }
                return ["\(notification.method): a client sends no such notification"]
            }
            switch notification.method {
            case Contract.Connection.challengeMethod:
                return validate(connection["challenge"], notification.params ?? .null, at: "challenge")
            case Contract.Connection.eventMethod:
                let object = notification.params?.objectValue ?? [:]
                guard let topic = object["topic"]?.stringValue, let data = object["data"] else {
                    return ["event: needs topic and data"]
                }
                if provisionalTopics.contains(topic) { return [] }
                guard let rule = root["topics"]?.objectValue?[topic]?.objectValue else {
                    return ["event: the schema has no topic \(topic)"]
                }
                return validate(rule["data"], data, at: "event \(topic)")
            default:
                return ["\(notification.method): the core sends no such notification"]
            }
        case .response(let response):
            guard !fromClient else { return ["a client answers nothing"] }
            guard let called = seen.calls.removeValue(forKey: response.id) else {
                return ["an answer to \(response.id), which was never asked"]
            }
            switch response.outcome {
            case .error(let error):
                var object = JSONObject([("code", .number(Double(error.code))), ("message", .string(error.message))])
                if let data = error.data { object["data"] = .object(data) }
                return validate(["$ref": "#/$defs/CoreError"], .object(object), at: "\(called) error")
            case .result(let result):
                if ["hello", "subscribe", "unsubscribe"].contains(called) {
                    return validate(connection[called]?.objectValue?["result"], result, at: called)
                }
                if provisionalMethods.contains(called) { return [] }
                guard let known = method(called) else {
                    return ["\(called): answered, but the schema has no such method"]
                }
                return validate(known["result"], result, at: called)
            }
        }
    }

    private static func kind(_ value: JSONValue) -> String {
        switch value {
        case .null: "null"
        case .bool: "boolean"
        case .number(let n): n.isFinite && n.rounded(.towardZero) == n ? "integer" : "number"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }

    private static func same(_ a: JSONValue, _ b: JSONValue) -> Bool {
        if case .number(let x) = a, case .number(let y) = b { return x == y }
        return a == b
    }
}
