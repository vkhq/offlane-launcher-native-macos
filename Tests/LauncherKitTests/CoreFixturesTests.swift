import Foundation
import Testing

@testable import LauncherKit

/// The launcher fixtures packed in the core's release (copied to
/// reference/offlane-core/tests/fixtures/launcher by
/// scripts/update-core-reference.sh): a launcher's session with the
/// launcher test server, recorded from the socket (messages.json), and each
/// of its messages as the core's encoder frames it (frames.json).
private enum Recorded {
    static let folder = Repo.root.appendingPathComponent("reference/offlane-core/tests/fixtures/launcher")

    static func json(_ name: String) -> JSONObject {
        let bytes = Array(try! Data(contentsOf: folder.appendingPathComponent(name)))
        return try! JSONText.parse(bytes).objectValue!
    }

    /// Each message, with who sent it.
    static let messages: [(fromClient: Bool, message: JSONValue)] = json("messages.json")["messages"]!.arrayValue!.map {
        let entry = $0.objectValue!
        return (entry["from"]?.stringValue == "client", entry["message"]!)
    }

    /// Each message's frame, with who sent it.
    static let frames: [(fromClient: Bool, bytes: [UInt8])] = json("frames.json")["frames"]!.arrayValue!.map {
        let entry = $0.objectValue!
        return (entry["from"]?.stringValue == "client", bytes(hex: entry["hex"]!.stringValue!))
    }

    /// A binary frame, with its bytes.
    static let binary: [(bytes: [UInt8], frame: [UInt8])] = json("frames.json")["binary"]!.arrayValue!.map {
        let entry = $0.objectValue!
        return (bytes(hex: entry["bytes"]!.stringValue!), bytes(hex: entry["hex"]!.stringValue!))
    }

    static func bytes(hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            out.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        return out
    }

    /// The messages of one side, as WireMessages.
    static func parsed(fromClient: Bool) throws -> [WireMessage] {
        try messages.filter { $0.fromClient == fromClient }.map { try WireMessage.parse($0.message) }
    }
}

@Suite struct CoreFixturesTests {
    @Test func theFixturesAreThere() {
        #expect(Recorded.messages.count > 20)
        #expect(Recorded.frames.count == Recorded.messages.count)
        #expect(!Recorded.binary.isEmpty)
    }

    /// Each message, written by the launcher's encoder, is the core's frame
    /// byte for byte.
    @Test func eachMessageIsWrittenAsTheCoresEncoderWritesIt() throws {
        for (index, (recorded, frame)) in zip(Recorded.messages, Recorded.frames).enumerated() {
            #expect(recorded.fromClient == frame.fromClient)
            let written = try WireCodec.encode(json: recorded.message)
            #expect(written == frame.bytes, "message \(index)")
        }
        for binary in Recorded.binary {
            #expect(try WireCodec.encodeBinary(binary.bytes) == binary.frame)
        }
    }

    /// Each side's frames, read as one stream, are its messages in order:
    /// the core's by the launcher's reader, the launcher's as the core
    /// reads them.
    @Test func eachSidesFramesReadBackAsItsMessages() throws {
        for fromClient in [false, true] {
            var reader = MessageReader(side: fromClient ? .core : .client)
            let stream = Recorded.frames.filter { $0.fromClient == fromClient }.flatMap(\.bytes)
            // Cut in odd places, as a socket may.
            var read: [Incoming] = []
            var start = 0
            while start < stream.count {
                let end = min(stream.count, start + 997)
                read += try reader.push(stream[start..<end])
                start = end
            }
            let messages: [WireMessage] = read.compactMap {
                switch $0 {
                case .request(let r): .request(r)
                case .notification(let n): .notification(n)
                case .response(let r): .response(r)
                case .binary: nil
                }
            }
            #expect(messages == (try Recorded.parsed(fromClient: fromClient)))
        }
    }

    /// The session, both ways, is the schema at `CORE_PIN`, as the fake
    /// core holds its own messages to it.
    @Test func theSessionFitsTheSchema() throws {
        var seen = SchemaCheck.Conversation()
        var problems: [String] = []
        for (fromClient, message) in Recorded.messages {
            problems += SchemaCheck.core.problems(try WireMessage.parse(message), fromClient: fromClient, seen: &seen)
        }
        #expect(problems == [])
    }

    /// The native search's answers and every event are read as the
    /// generated types, and written back unchanged; the search's answers
    /// draw as the panel's `SearchAnswer`, which is the core's own shape.
    @Test func eachAnswerAndEventIsReadAsItsType() throws {
        var asked: [Int: String] = [:]
        var searches = 0
        var parts = 0
        for (fromClient, json) in Recorded.messages {
            switch try WireMessage.parse(json) {
            case .request(let request) where fromClient:
                asked[request.id] = request.method
                if request.method == Contract.Methods.NativeSearch.name {
                    let params = try (request.params ?? .null).decode(Contract.NativeSearchParams.self)
                    #expect(try JSONValue(encoding: params) == request.params)
                }
            case .response(let response):
                guard case .result(let result) = response.outcome,
                      asked[response.id] == Contract.Methods.NativeSearch.name else { continue }
                let answer = try result.decode(Contract.NativeSearchAnswer.self)
                #expect(try JSONValue(encoding: answer) == result)
                let drawn = try result.decode(SearchAnswer.self)
                #expect(drawn == SearchAnswer(answer))
                #expect(drawn.part == 0)
                searches += 1
            case .notification(let notification) where notification.method == Contract.Connection.eventMethod:
                let params = try #require(notification.params?.objectValue)
                let topic = try #require(params["topic"]?.stringValue)
                let event = try Contract.Topic(topic: topic, data: params["data"] ?? .null)
                if case .unknown = event { Issue.record("\(topic) not read") }
                #expect(try event.data == params["data"])
                if case .nativeResults(let answer) = event {
                    #expect(SearchAnswer(answer).part > 0)
                    #expect(topic == SearchAnswer.topic)
                    parts += 1
                }
            default:
                break
            }
        }
        #expect(searches >= 3)
        #expect(parts >= 1)
    }

    /// A search's rows read as the panel draws them: Safari for "saf",
    /// with its footer; "holiday" with no Files section and Search in Files
    /// first of its last rows, answered at once; and the files view's
    /// ("f holiday") files, which came later on their own topic.
    @Test func theRecordedSearchesDrawAsThePanelDrawsThem() throws {
        var asked: [Int: String] = [:]
        var drawn: [Int: SearchAnswer] = [:]
        var later: [SearchAnswer] = []
        for (fromClient, json) in Recorded.messages {
            switch try WireMessage.parse(json) {
            case .request(let request) where fromClient && request.method == Contract.Methods.NativeSearch.name:
                asked[request.id] = request.params?.objectValue?["text"]?.stringValue
            case .response(let response):
                if asked[response.id] != nil, case .result(let result) = response.outcome {
                    let answer = try result.decode(SearchAnswer.self)
                    drawn[answer.seq] = answer
                }
            case .notification(let n):
                if n.params?.objectValue?["topic"]?.stringValue == SearchAnswer.topic {
                    later.append(try n.params!.objectValue!["data"]!.decode(SearchAnswer.self))
                }
            default:
                break
            }
        }
        let saf = try #require(drawn[1])
        #expect(saf.sections.first?.items.first?.title == "Safari")
        let safari = try #require(saf.item("app:com.apple.Safari"))
        #expect(safari.actions.first == "open")
        #expect(saf.footers[safari.id]?.first?.keys == ["↵"])
        let holiday = try #require(drawn[2])
        #expect(holiday.done)
        #expect(!holiday.sections.map(\.heading).contains("Files"))
        #expect(holiday.sections.last?.items.first?.id == RowLook.Known.searchFiles)
        let files = try #require(later.first { $0.seq == 3 })
        #expect(files.done)
        #expect(files.sections.map(\.heading).contains("Files"))
    }

    /// Clipboard History, as the core's server opens it with a copy in
    /// it, draws its bar from the core's footers for the row, ⌘K's with
    /// them (the row has actions). Since core 1.20.1 the core says itself
    /// that a paste can be made (its server's stand-in can), so ↵ pastes.
    @Test func aRecordedListViewDrawsItsBarFromTheCoresFooters() throws {
        var bars: [FooterShown] = []
        for (fromClient, json) in Recorded.messages where !fromClient {
            guard case .response(let response) = try WireMessage.parse(json),
                  case .result(let result) = response.outcome,
                  let value = result.objectValue?["value"], value.objectValue?["kind"] == "push",
                  case .list = try value.decode(Contract.PushedView.self).view else { continue }
            let pushed = try value.decode(Contract.PushedView.self)
            let open = OpenView(viewId: pushed.viewId, view: pushed.view)
            guard open.selectedItem != nil else { continue }
            bars.append(open.footer(note: nil))
        }
        let bar = try #require(bars.last)
        #expect(bar.entries == [
            FooterShown.Entry(label: "Paste", keys: ["↵"]),
            FooterShown.Entry(label: "Copy to Clipboard", keys: ["⌘", "↵"]),
            FooterShown.Entry(label: "Actions", keys: ["⌘", "K"]),
        ])
    }

    /// The session's welcome names the release it was recorded with.
    @Test func theSessionWasRecordedWithThisRelease() throws {
        let welcomes = Recorded.messages.compactMap { fromClient, json -> Contract.Welcome? in
            guard !fromClient, case .response(let response)? = try? WireMessage.parse(json),
                  case .result(let result) = response.outcome, result.objectValue?["principal"] != nil else { return nil }
            return try? result.decode(Contract.Welcome.self)
        }
        let welcome = try #require(welcomes.first)
        #expect(welcome.core == Contract.coreVersion)
    }
}
