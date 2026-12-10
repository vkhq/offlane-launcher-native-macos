import Foundation
#if canImport(os)
import os
#endif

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
/// (an `unknown` case) and left alone; this says so once per value. Each line
/// also goes to the unified log (subsystem `app.offlane.launcher`, category
/// `contract`), so a failure on an installed Mac can be read with
/// `log show --predicate 'subsystem == "app.offlane.launcher"'`. A line
/// names kinds, methods, topics and ids, never what the person typed, a
/// clipboard's text or what is selected: an error is said by `describe`,
/// which leaves out any value it quotes.
public enum ContractLog {
    /// The unified log's subsystem and category for the contract's lines.
    public static let subsystem = "app.offlane.launcher"
    public static let category = "contract"

    private final class Sink: @unchecked Sendable {
        let lock = NSLock()
        var write: @Sendable (String) -> Void = { line in
            FileHandle.standardError.write(Data(("Offlane Launcher: " + line + "\n").utf8))
        }
    }

    private static let sink = Sink()
    #if canImport(os)
    private static let logger = Logger(subsystem: subsystem, category: category)
    #endif

    /// Where lines go besides the unified log (standard error unless
    /// changed, as tests do).
    public static func redirect(_ write: @escaping @Sendable (String) -> Void) {
        sink.lock.lock()
        sink.write = write
        sink.lock.unlock()
    }

    static func note(_ line: String) {
        #if canImport(os)
        // Public: a line holds nothing of the person's (see above).
        logger.notice("\(line, privacy: .public)")
        #endif
        sink.lock.lock()
        let write = sink.write
        sink.lock.unlock()
        write(line)
    }

    /// A kind of `type` this launcher doesn't know, left alone.
    static func unknown(_ type: String, _ field: String, _ value: String) {
        note("ignored a \(type) with \(field) \"\(value)\", which this launcher doesn't know")
    }

    /// An error as a line may say it: what kind of error, and for one
    /// reading JSON, where in it; never a value it quotes (a decoding
    /// error's own words can hold the text that didn't fit).
    public static func describe(_ error: any Error) -> String {
        guard let decoding = error as? DecodingError else {
            if let call = error as? CoreCallError {
                switch call {
                case .core(let core): return "the core answered \(core.code)"
                case .badAnswer: return "the core's answer didn't fit"
                default: return "\(call)"
                }
            }
            return String(describing: type(of: error))
        }
        func path(_ context: DecodingError.Context) -> String {
            let keys = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
            return keys.isEmpty ? "the top" : keys.joined(separator: ".")
        }
        switch decoding {
        case .typeMismatch(_, let context): return "a value of the wrong type at \(path(context))"
        case .valueNotFound(_, let context): return "no value at \(path(context))"
        case .keyNotFound(let key, let context): return "no \(key.stringValue) at \(path(context))"
        case .dataCorrupted(let context): return "a value that didn't fit at \(path(context))"
        @unknown default: return "a value that didn't fit"
        }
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
