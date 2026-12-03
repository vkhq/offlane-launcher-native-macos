import Foundation
import Testing

@testable import LauncherKit

/// The golden frames, faults and texts from the core's own wire code
/// (scripts/gen-golden-wire.mjs over reference/offlane-core).
private enum Golden {
    static let wire: JSONObject = {
        let bytes = Array(try! Fixtures.data("golden/wire.json"))
        return try! JSONText.parse(bytes).objectValue!
    }()

    static func list(_ key: String) -> [JSONObject] {
        wire[key]!.arrayValue!.map { $0.objectValue! }
    }
}

private func bytes(hex: String) -> [UInt8] {
    var out: [UInt8] = []
    var i = hex.startIndex
    while i < hex.endIndex {
        let j = hex.index(i, offsetBy: 2)
        out.append(UInt8(hex[i..<j], radix: 16)!)
        i = j
    }
    return out
}

private func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

/// What a reader handed on, in the goldens' shape.
private func shown(_ incoming: Incoming) -> JSONValue {
    switch incoming {
    case .request(let r): ["type": "request", "message": WireMessage.request(r).json]
    case .notification(let n): ["type": "notification", "message": WireMessage.notification(n).json]
    case .response(let r): ["type": "response", "message": WireMessage.response(r).json]
    case .binary(let id, let bytes): ["type": "binary", "id": .number(Double(id)), "hex": .string(hex(bytes))]
    }
}

/// Feeds a reader the stream cut at these offsets, until it refuses a piece.
private func read(_ side: WireSide, _ stream: [UInt8], cuts: [Int]) -> (incoming: [JSONValue], fault: WireFault?) {
    var reader = MessageReader(side: side)
    var got: [JSONValue] = []
    var start = 0
    for end in cuts + [stream.count] {
        do {
            got += try reader.push(stream[start..<end]).map(shown)
        } catch {
            return (got, error.fault)
        }
        start = end
    }
    return (got, nil)
}

private func outcome(_ golden: JSONObject) -> (incoming: [JSONValue], fault: WireFault?) {
    let fault = golden["fault"]!.stringValue.map { WireFault(rawValue: $0)! }
    return (golden["incoming"]!.arrayValue!, fault)
}

private func side(_ name: String) -> WireSide { name == "core" ? .core : .client }

@Suite struct WireGoldenTests {
    @Test func limitsAreTheCores() {
        let limits = Golden.wire["limits"]!.objectValue!
        #expect(limits["jsonrpc"] == .string(Wire.jsonrpc))
        #expect(limits["headerBytes"]?.safeInteger == Wire.headerBytes)
        #expect(limits["json"]?.safeInteger == Wire.limit(.json))
        #expect(limits["binary"]?.safeInteger == Wire.limit(.binary))
        #expect(limits["maxJSONDepth"]?.safeInteger == Wire.maxJSONDepth)
        #expect(limits["maxMethodLength"]?.safeInteger == Wire.maxMethodLength)
        let codes = limits["errorCodes"]!.objectValue!
        let ours: [String: Int] = [
            "invalid": ErrorCode.invalid, "noMethod": ErrorCode.noMethod, "badParams": ErrorCode.badParams,
            "failed": ErrorCode.failed, "unauthenticated": ErrorCode.unauthenticated,
            "forbidden": ErrorCode.forbidden, "rateLimited": ErrorCode.rateLimited,
        ]
        #expect(codes.count == ours.count)
        for (name, code) in ours { #expect(codes[name]?.safeInteger == code, "\(name)") }
    }

    @Test func messagesAreWrittenByteForByteAsTheCoreWritesThem() throws {
        let cases = Golden.list("encoded")
        #expect(cases.count >= 20)
        for golden in cases {
            let name = golden["name"]!.stringValue!
            let json = golden["message"]!
            let message = try WireMessage.parse(json)
            #expect(hex(try WireCodec.encode(message)) == golden["hex"]!.stringValue!, "\(name)")
            #expect(hex(try WireCodec.encode(json: json)) == golden["hex"]!.stringValue!, "\(name)")
        }
    }

    @Test func binaryFramesAreWrittenAsTheCoreWritesThem() throws {
        for golden in Golden.list("binary") {
            let frame = bytes(hex: golden["hex"]!.stringValue!)
            let body = Array(frame.dropFirst(Wire.headerBytes))
            #expect(try WireCodec.encodeBinary(body) == frame, "\(golden["name"]!)")
        }
    }

    @Test func whatTheCoreRefusesToSendIsRefusedHere() {
        for golden in Golden.list("refusedToSend") {
            let fault = WireFault(rawValue: golden["fault"]!.stringValue!)
            #expect(throws: WireError.self, "\(golden["name"]!)") { try WireCodec.encode(json: golden["message"]!) }
            do {
                _ = try WireMessage.parse(golden["message"]!)
            } catch {
                #expect(error.fault == fault, "\(golden["name"]!)")
            }
        }
    }

    @Test func bodiesAreReadAsTheCoreReadsThem() throws {
        let cases = Golden.list("bodies")
        #expect(cases.count >= 60)
        for golden in cases {
            let name = golden["name"]!.stringValue!
            let body = bytes(hex: golden["hex"]!.stringValue!)
            let frame = try WireCodec.encodeFrame(.json, body)
            for sideName in ["core", "client"] {
                let expected = golden[sideName]!.objectValue!
                let got = read(side(sideName), frame, cuts: [])
                if let fault = expected["fault"]?.stringValue {
                    #expect(got.fault?.rawValue == fault, "\(name), \(sideName)")
                    #expect(got.incoming.isEmpty, "\(name), \(sideName)")
                } else {
                    #expect(got.fault == nil, "\(name), \(sideName): \(String(describing: got.fault))")
                    let want: JSONValue = ["type": expected["type"]!, "message": expected["message"]!]
                    #expect(got.incoming == [want], "\(name), \(sideName)")
                }
            }
        }
    }

    @Test func streamsReadTheSameWholeAndAByteAtATime() {
        for golden in Golden.list("streams") {
            let name = golden["name"]!.stringValue!
            let stream = bytes(hex: golden["hex"]!.stringValue!)
            let which = side(golden["side"]!.stringValue!)
            let whole = outcome(golden["whole"]!.objectValue!)
            let byByte = outcome(golden["byByte"]!.objectValue!)

            let gotWhole = read(which, stream, cuts: [])
            #expect(gotWhole.incoming == whole.incoming, "\(name), whole")
            #expect(gotWhole.fault == whole.fault, "\(name), whole")

            let gotByByte = read(which, stream, cuts: Array(stream.indices.dropFirst()))
            #expect(gotByByte.incoming == byByte.incoming, "\(name), a byte at a time")
            #expect(gotByByte.fault == byByte.fault, "\(name), a byte at a time")
        }
    }

    @Test func aStreamCutAnywhereReadsTheSame() {
        for golden in Golden.list("streams") {
            let name = golden["name"]!.stringValue!
            let stream = bytes(hex: golden["hex"]!.stringValue!)
            guard stream.count < 4096 else { continue }
            let which = side(golden["side"]!.stringValue!)
            let byByte = outcome(golden["byByte"]!.objectValue!)
            for cut in 0...stream.count {
                for second in Set([cut, min(cut + 3, stream.count)]).sorted() {
                    let got = read(which, stream, cuts: cut == second ? [cut] : [cut, second])
                    #expect(got.fault == byByte.fault, "\(name) at \(cut), \(second)")
                    // What is handed on before a fault depends on where the
                    // bad frame's chunk began; it is never more than a byte
                    // at a time hands on, and never out of order.
                    #expect(Array(byByte.incoming.prefix(got.incoming.count)) == got.incoming, "\(name) at \(cut)")
                    if byByte.fault == nil { #expect(got.incoming == byByte.incoming, "\(name) at \(cut)") }
                }
            }
        }
    }

    @Test func nestingIsCountedAsTheCoreCountsIt() {
        for golden in Golden.list("depth") {
            let text = golden["text"]!.stringValue!
            let max = golden["max"]!.safeInteger!
            #expect(Wire.jsonDepthWithin(text, max) == golden["within"]!.boolValue!, "\(text) within \(max)")
        }
    }

    @Test func methodNamesAreTheCores() {
        for golden in Golden.list("methodNames") {
            let name = golden["name"]!.stringValue!
            #expect(Wire.isMethodName(name) == golden["ok"]!.boolValue!, "\(name.debugDescription)")
        }
    }
}

@Suite struct WireRuleTests {
    private let ok = try! WireCodec.encode(.response(WireResponse(id: 1, result: 1)))

    @Test func anOversizedHeaderIsRefusedBeforeAnyBody() throws {
        var reader = MessageReader(side: .client)
        let limit = UInt32(Wire.limit(.json) + 1)
        let header: [UInt8] = [UInt8(limit >> 24), UInt8(limit >> 16 & 0xFF), UInt8(limit >> 8 & 0xFF), UInt8(limit & 0xFF), 0]
        // Split inside the header: nothing is judged until it is whole.
        #expect(try reader.push(header.prefix(3)).isEmpty)
        #expect(throws: WireError(.tooLarge, "A frame was too large.")) { try reader.push(header.dropFirst(3)) }
    }

    @Test func aBodyOfExactlyTheLimitIsReadAndOneMoreIsNotSent() throws {
        let head = Array(#"{"jsonrpc":"2.0","id":1,"result":""#.utf8)
        let tail = Array(#""}"#.utf8)
        let filler = [UInt8](repeating: UInt8(ascii: "a"), count: Wire.limit(.json) - head.count - tail.count)
        let text = head + filler + tail
        #expect(text.count == Wire.limit(.json))
        var reader = MessageReader(side: .client)
        let got = try reader.push(try WireCodec.encodeFrame(.json, text))
        #expect(got.count == 1)
        #expect(throws: WireError.self) { try WireCodec.encodeFrame(.json, text + [0x20]) }
        #expect(throws: WireError.self) {
            try WireCodec.encodeBinary([UInt8](repeating: 0, count: Wire.limit(.binary) + 1))
        }
    }

    @Test func tenThousandFramesInOneChunkAreAllRead() throws {
        var stream: [UInt8] = []
        for id in 0..<10_000 { stream += try WireCodec.encode(.request(WireRequest(id: id, method: "jobs.list"))) }
        var reader = MessageReader(side: .core)
        let got = try reader.push(stream)
        #expect(got.count == 10_000)
        #expect(got.last == .request(WireRequest(id: 9_999, method: "jobs.list")))
    }

    @Test func aReaderStaysRefusedAfterItsFirstError() throws {
        var reader = MessageReader(side: .client)
        #expect(throws: WireError.self) { try reader.push(try WireCodec.encodeFrame(.json, Array("{".utf8))) }
        #expect(throws: WireError(.badJSON, "A message was not valid JSON.")) { try reader.push(ok) }
    }

    @Test func aBinaryAnswerPairsWithTheFrameAfterIt() throws {
        var reader = MessageReader(side: .client)
        let answer = try WireCodec.encode(json: ["jsonrpc": "2.0", "id": 7, "result": ["binary": true, "mime": "image/png"]])
        let got = try reader.push(answer + (try WireCodec.encodeBinary([9, 8, 7])) + ok)
        #expect(got.count == 3)
        #expect(got[1] == .binary(id: 7, bytes: [9, 8, 7]))
        if case .response(let response) = got[0] { #expect(response.announcesBinary) } else { Issue.record("not an answer") }
    }

    @Test func coreErrorsKeepTheirDataAndNewerFields() throws {
        let json: JSONValue = [
            "jsonrpc": "2.0", "id": 3,
            "error": ["code": -32000, "message": "Not done.", "data": ["category": "toolkit", "action": "install", "since": 2]],
        ]
        guard case .response(let response) = try WireMessage.parse(json), case .error(let error) = response.outcome else {
            Issue.record("not an error answer")
            return
        }
        #expect(error.code == ErrorCode.failed)
        #expect(error.category == "toolkit")
        #expect(error.action == "install")
        #expect(error.toolkit == nil)
        #expect(error.data?["since"] == 2)
        #expect(WireMessage.response(response).json == json)
    }
}

@Suite struct JSONTextTests {
    @Test func numbersAreWrittenAsJavaScriptWritesThem() {
        let cases: [(Double, String)] = [
            (0, "0"), (-0.0, "0"), (1, "1"), (-1, "-1"), (1.5, "1.5"), (0.1, "0.1"), (100, "100"),
            (1e21, "1e+21"), (1e20, "100000000000000000000"), (1e-7, "1e-7"), (1e-6, "0.000001"),
            (123456789.125, "123456789.125"), (9_007_199_254_740_992, "9007199254740992"),
            (-3.25e-12, "-3.25e-12"), (5e300, "5e+300"), (1.2345678901234568e29, "1.2345678901234568e+29"),
            (0.000123, "0.000123"), (2.5e-3, "0.0025"), (1.7976931348623157e308, "1.7976931348623157e+308"),
            (5e-324, "5e-324"), (.infinity, "null"), (.nan, "null"),
        ]
        for (number, text) in cases { #expect(JSONText.numberText(number) == text, "\(number)") }
    }

    @Test func keysKeepTheirOrderAndARepeatedKeyItsFirstPlace() throws {
        let value = try JSONText.parse(#"{"b":1,"a":2,"b":3}"#)
        #expect(JSONText.string(value) == #"{"b":3,"a":2}"#)
    }

    @Test func textIsWrittenAsJavaScriptWritesIt() {
        let value: JSONValue = .string("a\"b\\c/d\u{8}\u{c}\n\r\t\u{1}\u{1f}\u{7f}\u{2028}é🚀")
        #expect(JSONText.string(value) == "\"a\\\"b\\\\c/d\\b\\f\\n\\r\\t\\u0001\\u001f\u{7f}\u{2028}é🚀\"")
    }

    @Test func codableValuesCrossThroughJSONValue() throws {
        struct Thing: Codable, Equatable { let a: Int; let b: [String]; let c: Double? }
        let thing = Thing(a: 3, b: ["x"], c: 1.5)
        let value = try JSONValue(encoding: thing)
        #expect(value == ["a": 3, "b": ["x"], "c": 1.5])
        #expect(try value.decode(Thing.self) == thing)
    }
}
