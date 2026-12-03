import Foundation

/// JSON text read and written as JavaScript's `JSON.parse` and
/// `JSON.stringify` do, so a message the core writes is read the same here,
/// and a message written here is byte for byte what the core would write.
public enum JSONText {
    /// Why some text isn't JSON.
    public struct Malformed: Error, Equatable, Sendable {
        public let offset: Int
    }

    /// Nesting beyond this is refused even when unchecked: the wire checks
    /// a far smaller depth before parsing, so this only bounds recursion.
    static let recursionLimit = 512

    // MARK: Reading

    /// Parses UTF-8 JSON text. The bytes must already be valid UTF-8
    /// (`UTF8Check.isValid`); text inside strings is taken as it is.
    public static func parse(_ bytes: [UInt8]) throws(Malformed) -> JSONValue {
        var parser = Parser(bytes: bytes)
        parser.skipSpace()
        let value = try parser.value(depth: 0)
        parser.skipSpace()
        guard parser.at == bytes.count else { throw Malformed(offset: parser.at) }
        return value
    }

    public static func parse(_ text: String) throws(Malformed) -> JSONValue {
        try parse(Array(text.utf8))
    }

    private struct Parser {
        let bytes: [UInt8]
        var at = 0

        func fail() -> Malformed { Malformed(offset: at) }

        mutating func skipSpace() {
            while at < bytes.count {
                switch bytes[at] {
                case 0x20, 0x09, 0x0A, 0x0D: at += 1
                default: return
                }
            }
        }

        mutating func literal(_ word: StaticString) throws(Malformed) {
            let count = word.utf8CodeUnitCount
            guard at + count <= bytes.count else { throw fail() }
            let start = word.utf8Start
            for i in 0..<count where bytes[at + i] != start[i] { throw fail() }
            at += count
        }

        mutating func value(depth: Int) throws(Malformed) -> JSONValue {
            guard at < bytes.count else { throw fail() }
            switch bytes[at] {
            case UInt8(ascii: "{"): return .object(try object(depth: depth + 1))
            case UInt8(ascii: "["): return .array(try array(depth: depth + 1))
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try literal("true"); return .bool(true)
            case UInt8(ascii: "f"): try literal("false"); return .bool(false)
            case UInt8(ascii: "n"): try literal("null"); return .null
            case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .number(try number())
            default: throw fail()
            }
        }

        mutating func object(depth: Int) throws(Malformed) -> JSONObject {
            guard depth <= JSONText.recursionLimit else { throw fail() }
            at += 1
            var object = JSONObject()
            skipSpace()
            if at < bytes.count, bytes[at] == UInt8(ascii: "}") { at += 1; return object }
            while true {
                skipSpace()
                guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { throw fail() }
                let key = try string()
                skipSpace()
                guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { throw fail() }
                at += 1
                skipSpace()
                object[key] = try value(depth: depth)
                skipSpace()
                guard at < bytes.count else { throw fail() }
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                if bytes[at] == UInt8(ascii: "}") { at += 1; return object }
                throw fail()
            }
        }

        mutating func array(depth: Int) throws(Malformed) -> [JSONValue] {
            guard depth <= JSONText.recursionLimit else { throw fail() }
            at += 1
            var array: [JSONValue] = []
            skipSpace()
            if at < bytes.count, bytes[at] == UInt8(ascii: "]") { at += 1; return array }
            while true {
                skipSpace()
                array.append(try value(depth: depth))
                skipSpace()
                guard at < bytes.count else { throw fail() }
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                if bytes[at] == UInt8(ascii: "]") { at += 1; return array }
                throw fail()
            }
        }

        mutating func hex4() throws(Malformed) -> UInt16 {
            guard at + 4 <= bytes.count else { throw fail() }
            var unit: UInt16 = 0
            for _ in 0..<4 {
                let c = bytes[at]
                let digit: UInt8
                switch c {
                case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = c - UInt8(ascii: "0")
                case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = c - UInt8(ascii: "a") + 10
                case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = c - UInt8(ascii: "A") + 10
                default: throw fail()
                }
                unit = unit << 4 | UInt16(digit)
                at += 1
            }
            return unit
        }

        mutating func string() throws(Malformed) -> String {
            at += 1  // the opening quote
            var out: [UInt8] = []
            var units: [UInt16] = []  // \u escapes in a row, joined as UTF-16
            func flush(_ out: inout [UInt8], _ units: inout [UInt16]) {
                guard !units.isEmpty else { return }
                // A lone surrogate can't be held by a Swift string: it
                // becomes U+FFFD, the only place this differs from JavaScript.
                out.append(contentsOf: Array(String(decoding: units, as: UTF16.self).utf8))
                units.removeAll()
            }
            while true {
                guard at < bytes.count else { throw fail() }
                let c = bytes[at]
                if c == UInt8(ascii: "\"") {
                    at += 1
                    flush(&out, &units)
                    return String(decoding: out, as: UTF8.self)
                }
                if c < 0x20 { throw fail() }
                if c != UInt8(ascii: "\\") {
                    flush(&out, &units)
                    out.append(c)
                    at += 1
                    continue
                }
                at += 1
                guard at < bytes.count else { throw fail() }
                let e = bytes[at]
                at += 1
                if e == UInt8(ascii: "u") {
                    units.append(try hex4())
                    continue
                }
                flush(&out, &units)
                switch e {
                case UInt8(ascii: "\""): out.append(0x22)
                case UInt8(ascii: "\\"): out.append(0x5C)
                case UInt8(ascii: "/"): out.append(0x2F)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                default: at -= 1; throw fail()
                }
            }
        }

        mutating func digits() -> Int {
            let start = at
            while at < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[at]) { at += 1 }
            return at - start
        }

        mutating func number() throws(Malformed) -> Double {
            let start = at
            if bytes[at] == UInt8(ascii: "-") { at += 1 }
            guard at < bytes.count else { throw fail() }
            if bytes[at] == UInt8(ascii: "0") {
                at += 1
            } else if digits() == 0 {
                throw fail()
            }
            if at < bytes.count, bytes[at] == UInt8(ascii: ".") {
                at += 1
                guard digits() > 0 else { throw fail() }
            }
            if at < bytes.count, bytes[at] == UInt8(ascii: "e") || bytes[at] == UInt8(ascii: "E") {
                at += 1
                if at < bytes.count, bytes[at] == UInt8(ascii: "+") || bytes[at] == UInt8(ascii: "-") { at += 1 }
                guard digits() > 0 else { throw fail() }
            }
            let text = String(decoding: bytes[start..<at], as: UTF8.self)
            // Swift reads as JavaScript does: the nearest double, ±infinity
            // past the largest.
            guard let number = Double(text) else { throw Malformed(offset: start) }
            return number
        }
    }

    // MARK: Writing

    /// The value as `JSON.stringify` writes it: no spaces, keys in order.
    public static func write(_ value: JSONValue) -> [UInt8] {
        var out: [UInt8] = []
        write(value, into: &out)
        return out
    }

    public static func string(_ value: JSONValue) -> String {
        String(decoding: write(value), as: UTF8.self)
    }

    static func write(_ value: JSONValue, into out: inout [UInt8]) {
        switch value {
        case .null: out.append(contentsOf: Array("null".utf8))
        case .bool(let b): out.append(contentsOf: Array((b ? "true" : "false").utf8))
        case .number(let n): out.append(contentsOf: Array(numberText(n).utf8))
        case .string(let s): writeString(s, into: &out)
        case .array(let array):
            out.append(UInt8(ascii: "["))
            for (i, element) in array.enumerated() {
                if i > 0 { out.append(UInt8(ascii: ",")) }
                write(element, into: &out)
            }
            out.append(UInt8(ascii: "]"))
        case .object(let object):
            out.append(UInt8(ascii: "{"))
            var first = true
            for (key, element) in object {
                if !first { out.append(UInt8(ascii: ",")) }
                first = false
                writeString(key, into: &out)
                out.append(UInt8(ascii: ":"))
                write(element, into: &out)
            }
            out.append(UInt8(ascii: "}"))
        }
    }

    static func writeString(_ s: String, into out: inout [UInt8]) {
        let hex = Array("0123456789abcdef".utf8)
        out.append(0x22)
        for c in s.utf8 {
            switch c {
            case 0x22: out.append(contentsOf: [0x5C, 0x22])
            case 0x5C: out.append(contentsOf: [0x5C, 0x5C])
            case 0x08: out.append(contentsOf: [0x5C, UInt8(ascii: "b")])
            case 0x0C: out.append(contentsOf: [0x5C, UInt8(ascii: "f")])
            case 0x0A: out.append(contentsOf: [0x5C, UInt8(ascii: "n")])
            case 0x0D: out.append(contentsOf: [0x5C, UInt8(ascii: "r")])
            case 0x09: out.append(contentsOf: [0x5C, UInt8(ascii: "t")])
            case 0..<0x20:
                out.append(contentsOf: [0x5C, UInt8(ascii: "u"), 0x30, 0x30, hex[Int(c >> 4)], hex[Int(c & 0xF)]])
            default: out.append(c)
            }
        }
        out.append(0x22)
    }

    /// A number as JavaScript writes it (Number::toString): the shortest
    /// digits that read back the same, placed as JavaScript places them.
    /// Infinity and NaN are written as null, as `JSON.stringify` does.
    public static func numberText(_ n: Double) -> String {
        guard n.isFinite else { return "null" }
        if n == 0 { return "0" }
        let negative = n < 0
        // Swift's description gives the same shortest round-trip digits;
        // only where it puts them differs.
        let (digits, point) = shortestDigits(abs(n))
        let k = digits.count
        var text: String
        if k <= point && point <= 21 {
            text = digits + String(repeating: "0", count: point - k)
        } else if 0 < point && point <= 21 {
            let i = digits.index(digits.startIndex, offsetBy: point)
            text = digits[..<i] + "." + digits[i...]
        } else if -6 < point && point <= 0 {
            text = "0." + String(repeating: "0", count: -point) + digits
        } else {
            let e = point - 1
            let mantissa = k == 1 ? digits : String(digits.prefix(1)) + "." + digits.dropFirst()
            text = mantissa + "e" + (e < 0 ? "-" : "+") + String(abs(e))
        }
        return negative ? "-" + text : text
    }

    /// The shortest significant digits of a positive finite double, and
    /// where the decimal point goes: value = 0.digits × 10^point.
    static func shortestDigits(_ n: Double) -> (String, Int) {
        let description = n.description  // e.g. "1.5", "1e-07", "1.2345e+29", "100.0"
        var mantissa = Substring(description)
        var exponent = 0
        if let e = description.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = description[..<e]
            exponent = Int(description[description.index(after: e)...])!
        }
        var digits = ""
        var point = 0
        var seenPoint = false
        for c in mantissa {
            if c == "." { seenPoint = true; continue }
            digits.append(c)
            if !seenPoint { point += 1 }
        }
        // Leading zeros (as in "0.001") move the point.
        while digits.first == "0" && digits.count > 1 {
            digits.removeFirst()
            point -= 1
        }
        while digits.last == "0" && digits.count > 1 { digits.removeLast() }
        return (digits, point + exponent)
    }
}

/// UTF-8 checked as the WHATWG decoder with `fatal: true` checks it (what
/// the core reads bodies with): no overlong forms, no surrogates, nothing
/// past U+10FFFF, nothing cut off.
public enum UTF8Check {
    public static func isValid(_ bytes: [UInt8]) -> Bool {
        var i = 0
        let n = bytes.count
        while i < n {
            let b = bytes[i]
            if b < 0x80 { i += 1; continue }
            var need = 0
            var lower: UInt8 = 0x80
            var upper: UInt8 = 0xBF
            switch b {
            case 0xC2...0xDF: need = 1
            case 0xE0: need = 2; lower = 0xA0
            case 0xE1...0xEC, 0xEE...0xEF: need = 2
            case 0xED: need = 2; upper = 0x9F
            case 0xF0: need = 3; lower = 0x90
            case 0xF1...0xF3: need = 3
            case 0xF4: need = 3; upper = 0x8F
            default: return false
            }
            guard i + need < n else { return false }
            for j in 1...need {
                let c = bytes[i + j]
                let lo: UInt8 = j == 1 ? lower : 0x80
                let hi: UInt8 = j == 1 ? upper : 0xBF
                if c < lo || c > hi { return false }
            }
            i += need + 1
        }
        return true
    }
}
