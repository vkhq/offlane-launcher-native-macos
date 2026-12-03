import Foundation

/// The launcher's contract with the core: the types its methods take and
/// give, and its events. The types themselves are generated
/// (`ContractTypes.swift`, by `scripts/gen-contract.mjs`); this file holds
/// what they lean on.
public enum Contract {}

/// One of the core's launcher methods: its name on the wire, what it takes
/// and what it answers.
public protocol ContractMethod {
    associatedtype Params: Codable & Sendable
    associatedtype Result: Codable & Sendable
    static var name: String { get }
}

/// One of the messages the launcher sends without waiting for an answer.
public protocol ContractNotice {
    associatedtype Params: Codable & Sendable
    static var name: String { get }
}

extension Contract {
    /// What a method that takes nothing takes, or one that answers nothing
    /// answers: written as nothing (the params are left out), read from
    /// anything.
    public struct Nothing: Codable, Sendable, Hashable {
        public init() {}
        public init(from decoder: Decoder) throws {}
        public func encode(to encoder: Encoder) throws {
            var single = encoder.singleValueContainer()
            try single.encodeNil()
        }
    }

    /// A value that is text or a yes-or-no, as a form's values are.
    public enum StringOrBool: Codable, Sendable, Hashable {
        case string(String)
        case bool(Bool)

        public init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let bool = try? single.decode(Bool.self) {
                self = .bool(bool)
            } else {
                self = .string(try single.decode(String.self))
            }
        }

        public func encode(to encoder: Encoder) throws {
            var single = encoder.singleValueContainer()
            switch self {
            case .string(let string): try single.encode(string)
            case .bool(let bool): try single.encode(bool)
            }
        }
    }

    /// Params for a method, as the wire carries them: nothing is left out.
    public static func params<P: Encodable>(_ params: P) throws -> JSONValue? {
        if P.self == Nothing.self { return nil }
        return try JSONValue(encoding: params)
    }
}

/// Where the contract notes what it read but doesn't know: a kind of
/// answer, event or view a newer core sends. Such a value is kept as it came
/// (an `unknown` case) and left alone; this says so once per value.
public enum ContractLog {
    private final class Sink: @unchecked Sendable {
        let lock = NSLock()
        var write: @Sendable (String) -> Void = { line in
            FileHandle.standardError.write(Data(("Offlane Launcher: " + line + "\n").utf8))
        }
    }

    private static let sink = Sink()

    /// Where lines go (standard error unless changed, as tests do).
    public static func redirect(_ write: @escaping @Sendable (String) -> Void) {
        sink.lock.lock()
        sink.write = write
        sink.lock.unlock()
    }

    static func note(_ line: String) {
        sink.lock.lock()
        let write = sink.write
        sink.lock.unlock()
        write(line)
    }

    /// A kind of `type` this launcher doesn't know, left alone.
    static func unknown(_ type: String, _ field: String, _ value: String) {
        note("ignored a \(type) with \(field) \"\(value)\", which this launcher doesn't know")
    }
}

// Helpers the generated decoders use.
extension KeyedDecodingContainer where Key == AnyCodingKey {
    /// Every key not among `known`, with its value, in a fixed order.
    func unknownFields(known: Set<String>) throws -> JSONObject {
        var fields = JSONObject()
        for key in allKeys.sorted(by: { $0.stringValue < $1.stringValue }) where !known.contains(key.stringValue) {
            fields[key.stringValue] = try decode(JSONValue.self, forKey: key)
        }
        return fields
    }
}

extension KeyedEncodingContainer where Key == AnyCodingKey {
    mutating func encode(unknownFields: JSONObject) throws {
        for (key, value) in unknownFields { try encode(value, forKey: AnyCodingKey(key)) }
    }

    /// A field that is there even when empty: written as null.
    mutating func encodeNullable<T: Encodable>(_ value: T?, forKey key: AnyCodingKey) throws {
        if let value { try encode(value, forKey: key) } else { try encodeNil(forKey: key) }
    }
}
