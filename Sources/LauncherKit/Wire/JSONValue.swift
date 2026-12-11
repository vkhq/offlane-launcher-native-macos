import Foundation

/// A JSON value as the core's messages carry it. Objects keep their keys in
/// the order they came (or were set), so a message is written back exactly
/// as JavaScript's `JSON.stringify` would write it; equality ignores that
/// order, as a reader does.
public enum JSONValue: Sendable, Hashable {
    case null
    case bool(Bool)
    /// Every JSON number is a double, as in JavaScript.
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public var objectValue: JSONObject? {
        if case .object(let object) = self { return object }
        return nil
    }

    public var stringValue: String? {
        if case .string(let string) = self { return string }
        return nil
    }

    public var numberValue: Double? {
        if case .number(let number) = self { return number }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let bool) = self { return bool }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let array) = self { return array }
        return nil
    }

    public var isNull: Bool { self == .null }

    /// The number, if it is a whole number JSON keeps exactly (JavaScript's
    /// `Number.isSafeInteger`).
    public var safeInteger: Int? {
        guard case .number(let number) = self, number.isFinite, number.rounded(.towardZero) == number,
              abs(number) <= JSONValue.maxSafeInteger
        else { return nil }
        return Int(number)
    }

    /// 2^53 − 1.
    public static let maxSafeInteger: Double = 9_007_199_254_740_991
}

/// A JSON object whose keys keep their order. A key set again keeps its
/// first place, as in JavaScript.
public struct JSONObject: Sendable, Hashable, Sequence {
    public private(set) var keys: [String] = []
    private var values: [String: JSONValue] = [:]

    public init() {}

    public init(_ pairs: [(String, JSONValue)]) {
        for (key, value) in pairs { self[key] = value }
    }

    public subscript(key: String) -> JSONValue? {
        get { values[key] }
        set {
            if let newValue {
                if values.updateValue(newValue, forKey: key) == nil { keys.append(key) }
            } else if values.removeValue(forKey: key) != nil {
                keys.removeAll { $0 == key }
            }
        }
    }

    public var count: Int { keys.count }
    public var isEmpty: Bool { keys.isEmpty }

    public func has(_ key: String) -> Bool { values[key] != nil }

    /// Whether every key is one of these.
    public func onlyKeys(_ allowed: Set<String>) -> Bool { keys.allSatisfy(allowed.contains) }

    public func makeIterator() -> some IteratorProtocol<(key: String, value: JSONValue)> {
        keys.lazy.map { (key: $0, value: values[$0]!) }.makeIterator()
    }

    public static func == (a: JSONObject, b: JSONObject) -> Bool { a.values == b.values }
    public func hash(into hasher: inout Hasher) { hasher.combine(values) }
}

extension JSONValue: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral,
    ExpressibleByDictionaryLiteral
{
    public init(nilLiteral: ()) { self = .null }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(JSONObject(elements)) }
}

extension JSONObject: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self.init(elements) }
}

/// An object with nothing said of its fields (a topic's `{}`), read and
/// written as it came.
extension JSONObject: Codable {
    public init(from decoder: Decoder) throws {
        guard case .object(let object) = try JSONValue(from: decoder) else {
            throw DecodingError.typeMismatch(
                JSONObject.self, .init(codingPath: decoder.codingPath, debugDescription: "Not an object."))
        }
        self = object
    }

    public func encode(to encoder: Encoder) throws {
        try JSONValue.object(self).encode(to: encoder)
    }
}

// MARK: - Codable

/// Any key, for reading and writing objects whose keys aren't known ahead.
public struct AnyCodingKey: CodingKey, Hashable, Sendable {
    public let stringValue: String
    public let intValue: Int?
    public init(_ string: String) { stringValue = string; intValue = nil }
    public init?(stringValue: String) { self.init(stringValue) }
    public init?(intValue: Int) { stringValue = String(intValue); self.intValue = intValue }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        if let keyed = try? decoder.container(keyedBy: AnyCodingKey.self) {
            var object = JSONObject()
            // Foundation's decoder gives keys in no fixed order; sort them so
            // a value read twice is the same.
            for key in keyed.allKeys.sorted(by: { $0.stringValue < $1.stringValue }) {
                object[key.stringValue] = try keyed.decode(JSONValue.self, forKey: key)
            }
            self = .object(object)
            return
        }
        if var list = try? decoder.unkeyedContainer() {
            var array: [JSONValue] = []
            while !list.isAtEnd { array.append(try list.decode(JSONValue.self)) }
            self = .array(array)
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            self = .null
        } else if let bool = try? single.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? single.decode(Double.self) {
            self = .number(number)
        } else {
            self = .string(try single.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .object(let object):
            var keyed = encoder.container(keyedBy: AnyCodingKey.self)
            for (key, value) in object { try keyed.encode(value, forKey: AnyCodingKey(key)) }
        case .array(let array):
            var list = encoder.unkeyedContainer()
            for value in array { try list.encode(value) }
        case .null:
            var single = encoder.singleValueContainer()
            try single.encodeNil()
        case .bool(let bool):
            var single = encoder.singleValueContainer()
            try single.encode(bool)
        case .number(let number):
            var single = encoder.singleValueContainer()
            if let whole = JSONValue.number(number).safeInteger {
                try single.encode(whole)
            } else {
                try single.encode(number)
            }
        case .string(let string):
            var single = encoder.singleValueContainer()
            try single.encode(string)
        }
    }
}

extension JSONValue {
    /// A Codable value as JSON (through Foundation's encoder; key order is
    /// the encoder's).
    public init(encoding value: some Encodable) throws {
        let data = try JSONEncoder().encode(value)
        self = try JSONText.parse(Array(data))
    }

    /// This value read as a Codable type.
    public func decode<T: Decodable>(_ type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(JSONText.write(self)))
    }

    /// This value read as a Codable type that may be `null`: `null` is
    /// nil, anything else is read as `T` and throws when it doesn't fit.
    /// (`try? decode(T?.self)` can't tell the two apart: `try?` flattens
    /// the optional, so a `null` and a value that doesn't fit both come
    /// out nil.)
    public func decodeUnlessNull<T: Decodable>(_ type: T.Type = T.self) throws -> T? {
        isNull ? nil : try decode(T.self)
    }
}
