import Foundation
import Testing

@testable import LauncherKit

/// Lines the contract notes, gathered for the tests that look for them.
private final class NotedLines: @unchecked Sendable {
    static let shared = NotedLines()
    private let lock = NSLock()
    private var lines: [String] = []

    init() {}

    func start() {
        ContractLog.redirect { line in NotedLines.shared.add(line) }
    }

    func add(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    func any(containing text: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return lines.contains { $0.contains(text) }
    }
}

/// The fixtures (fixtures/*.json): what the Electron launcher's main process
/// sends for each state, in today's shapes.
private enum Scenarios {
    static let directory = Repo.root.appendingPathComponent("fixtures")

    static let all: [(name: String, json: JSONObject)] = {
        let names = try! FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".json") && $0 != "text-widths.json" }
            .sorted()
        return names.map { name in
            let bytes = Array(try! Data(contentsOf: directory.appendingPathComponent(name)))
            return (name, try! JSONText.parse(bytes).objectValue!)
        }
    }()

    /// What the harness gives the page when a fixture says nothing.
    static let defaultState: JSONObject = [
        "enabledExternal": [], "ready": [], "cantRun": [:], "frecency": [:], "affinity": [:], "aliases": [:],
        "quicklinks": [], "locale": "en-US", "clipboardHistory": true, "pins": ["pinned": [], "hidden": []],
        "returnOnFile": "open", "confirmMs": 2000, "past": [], "hints": [],
        "numbers": ["decimal": ".", "group": ","], "moveKeys": ["ctrlNP": true, "ctrlJK": false],
        "escapeKey": "clear-first", "interfaceSize": "default", "slimStart": false, "matchStrictness": "default",
        "noMatchRows": ["order": [], "hidden": []], "walkthrough": .null, "comboKey": .null,
    ]
}

/// Reads JSON as a contract type and writes it back: it must come out as it
/// went in, whatever the order of its keys.
@discardableResult
private func roundTrip<T: Codable & Equatable>(_ type: T.Type, _ json: JSONValue, _ label: String) throws -> T {
    let value = try json.decode(T.self)
    let again = try JSONValue(encoding: value)
    #expect(again == json, "\(label) as \(T.self)")
    #expect(try again.decode(T.self) == value, "\(label) read again")
    return value
}

@Suite struct ContractRoundTripTests {
    @Test func everyFixtureCrossesTheContractUnchanged() throws {
        var crossed = 0
        for (name, fixture) in Scenarios.all {
            for key in ["apps", "files", "clips", "outputs"] {
                guard let list = fixture[key] else { continue }
                let items = try roundTrip([Contract.LauncherItem].self, list, "\(name) \(key)")
                for item in items {
                    // Every field the fixtures use is one the contract names.
                    #expect(item.unknownFields.isEmpty, "\(name) \(item.id): \(item.unknownFields.keys)")
                    #expect(item.actions.allSatisfy { $0.isKnown }, "\(name) \(item.id)")
                    #expect(item.source.isKnown, "\(name) \(item.id)")
                }
                crossed += items.count
            }
            if let context = fixture["context"] {
                try roundTrip(Contract.LauncherContext.self, context, "\(name) context")
                crossed += 1
            }
            if let runs = fixture["run"]?.objectValue {
                for (key, answer) in runs {
                    if case .array = answer {
                        let results = try roundTrip([Contract.RunResult].self, answer, "\(name) run \(key)")
                        #expect(!results.contains { if case .unknown = $0 { true } else { false } })
                    } else {
                        let result = try roundTrip(Contract.RunResult.self, answer, "\(name) run \(key)")
                        if case .unknown = result { Issue.record("\(name) run \(key) read as unknown") }
                    }
                    crossed += 1
                }
            }
            if let pushed = fixture["pushView"] {
                let event = try roundTrip(Contract.PushViewData.self, pushed, "\(name) pushView")
                if case .unknown = event.view { Issue.record("\(name): the view read as unknown") }
                if case .form(let form) = event.view {
                    for field in form.fields {
                        if case .unknown = field { Issue.record("\(name): a form field read as unknown") }
                    }
                }
                crossed += 1
            }
            if let submit = fixture["submit"] {
                let result = try roundTrip(Contract.FormResult.self, submit, "\(name) submit")
                if case .errors(let errors) = result {
                    #expect(!errors.errors.isEmpty)
                } else {
                    Issue.record("\(name): submit read as \(result.kind)")
                }
                crossed += 1
            }
            if let settings = fixture["settings"] {
                let state = try roundTrip(Contract.LauncherSettingsState.self, settings, "\(name) settings")
                #expect(state.unknownFields.isEmpty, "\(name) settings: \(state.unknownFields.keys)")
                crossed += 1
            }
            if let actions = fixture["actions"] {
                try roundTrip([String: [Contract.ActionDescriptor]].self, actions, "\(name) actions")
                crossed += 1
            }
            if let partial = fixture["state"]?.objectValue {
                var state = Scenarios.defaultState
                for (key, value) in partial { state[key] = value }
                let read = try roundTrip(Contract.LauncherState.self, .object(state), "\(name) state")
                #expect(read.unknownFields.isEmpty, "\(name) state: \(read.unknownFields.keys)")
                crossed += 1
            }
        }
        #expect(crossed > 60)
    }

    @Test func rowsAreMadeFromTheCoresItemsAsTheyWereReadBefore() throws {
        var made = 0
        for (name, fixture) in Scenarios.all {
            for key in ["apps", "files", "clips", "outputs"] {
                guard let list = fixture[key] else { continue }
                let core = try list.decode([Contract.LauncherItem].self)
                let rows = try list.decode([Item].self)
                #expect(core.map(Item.init) == rows, "\(name) \(key)")
                made += rows.count
            }
        }
        #expect(made > 20)
    }

    @Test func theDefaultStateCrosses() throws {
        let state = try roundTrip(Contract.LauncherState.self, .object(Scenarios.defaultState), "default state")
        #expect(state.confirmMs == 2000)
        #expect(state.returnOnFile == "open")
    }

    @Test func everyKindOfViewAndPatchCrosses() throws {
        let list: JSONValue = [
            "type": "list", "title": "Clipboard History", "search": "main", "detail": "side",
            "filter": ["label": "Kind", "options": [["value": "all", "label": "All"]], "value": "all"],
            "sections": [["title": "Today", "items": []]],
        ]
        let detail: JSONValue = [
            "type": "detail", "title": "About", "markdown": "# Hi", "text": "plain",
            "metadata": [["label": "Size", "value": "2 KB"]],
        ]
        for patch: JSONValue in [
            ["viewId": "v1", "op": "replace", "payload": detail],
            ["viewId": "v1", "op": "append-markdown", "payload": "more"],
            ["viewId": "v1", "op": "append-text", "payload": "more"],
            ["viewId": "v1", "op": "set-items", "payload": [["items": []]]],
        ] {
            let read = try roundTrip(Contract.ViewPatch.self, patch, "patch")
            if case .unknown = read { Issue.record("a patch read as unknown") }
        }
        guard case .list(let listView) = try roundTrip(Contract.LauncherView.self, list, "list") else {
            Issue.record("not a list view")
            return
        }
        #expect(listView.filter?.options.first?.label == "All")
        let tool: JSONValue = ["kind": "text", "text": "Copied"]
        #expect(try roundTrip(Contract.FormToolResult?.self, tool, "form tool") == .text(.init(text: "Copied")))
        #expect(try roundTrip(Contract.FormToolResult?.self, .null, "no form tool result") == nil)
    }
}

@Suite struct ContractUnknownTests {
    init() { NotedLines.shared.start() }

    @Test func fieldsANewerCoreAddsAreKeptAndWrittenBack() throws {
        let json: JSONValue = [
            "id": "app:/Applications/Safari.app", "source": "app", "title": "Safari", "actions": ["open"],
            "badgeColour": "#ff0000", "later": ["nested": [1, 2]],
        ]
        let item = try roundTrip(Contract.LauncherItem.self, json, "item")
        #expect(item.unknownFields["badgeColour"] == "#ff0000")
        #expect(item.unknownFields.count == 2)
    }

    @Test func aKindThisLauncherDoesNotKnowIsKeptNotedAndLeftAlone() throws {
        let answers: JSONValue = [
            ["kind": "done", "hide": true],
            ["kind": "teleport-to-mars", "where": "Jezero"],
            ["kind": "push", "viewId": "v2", "view": ["type": "detail", "title": "T", "markdown": ""]],
        ]
        let read = try roundTrip([Contract.RunResult].self, answers, "answers")
        #expect(read.count == 3)
        guard case .unknown(let value) = read[1] else {
            Issue.record("not kept as unknown")
            return
        }
        #expect(read[1].kind == "teleport-to-mars")
        #expect(value.objectValue?["where"] == "Jezero")
        #expect(NotedLines.shared.any(containing: "teleport-to-mars"))
        if case .push(let push) = read[2] { #expect(push.viewId == "v2") } else { Issue.record("not a push") }
    }

    @Test func aViewOrFieldOfAnUnknownKindDoesNotSpoilTheRest() throws {
        let form: JSONValue = [
            "type": "form", "title": "New", "submit": "Save",
            "fields": [
                ["id": "a", "label": "A", "kind": "text", "value": ""],
                ["id": "b", "label": "B", "kind": "colour-wheel-of-saturn", "value": "#fff"],
            ],
        ]
        guard case .form(let read) = try roundTrip(Contract.LauncherView.self, form, "form") else {
            Issue.record("not a form")
            return
        }
        if case .text(let text) = read.fields[0] { #expect(text.id == "a") } else { Issue.record("not a text field") }
        if case .unknown = read.fields[1] {} else { Issue.record("not kept as unknown") }
        #expect(NotedLines.shared.any(containing: "colour-wheel-of-saturn"))
    }

    @Test func wordsThisLauncherDoesNotKnowAreKept() throws {
        let item = try roundTrip(
            Contract.LauncherItem.self,
            ["id": "x", "source": "hologram", "title": "X", "actions": ["open", "beam-up"]], "item")
        #expect(item.actions == [.open, "beam-up"])
        #expect(!item.actions[1].isKnown)
        #expect(!item.source.isKnown)
    }

    @Test func topicsAreReadByNameAndUnknownOnesNoted() throws {
        let chunk: JSONValue = ["requestId": 4, "source": "file", "items": [], "done": true, "note": "Nothing found"]
        let event = try Contract.Topic(topic: "launcher:results", data: chunk)
        guard case .results(let results) = event else {
            Issue.record("not results")
            return
        }
        #expect(results.requestId == 4)
        #expect(results.done)
        #expect(try event.data == chunk)
        let other = try Contract.Topic(topic: "launcher:northern-lights", data: [:])
        #expect(other == .unknown(topic: "launcher:northern-lights", data: [:]))
        #expect(NotedLines.shared.any(containing: "launcher:northern-lights"))
    }

    /// The types are the schema's: every method, topic and shape of the
    /// release at `CORE_PIN`, and the schema itself, as generated.
    @Test func theTypesAreTheSchemas() throws {
        let schema = SchemaCheck.core.root
        #expect(schema["version"]?.stringValue == Contract.coreVersion)
        let methods = schema["methods"]?.objectValue ?? [:]
        let launchers = methods.filter { $0.value.objectValue?["scope"] == "launcher" }.map(\.key).sorted()
        #expect(Contract.Methods.names == launchers)
        let all = schema["topics"]?.objectValue ?? [:]
        let topics = all.keys.filter { all[$0]?.objectValue?["scope"] == "launcher" }.sorted()
        #expect(Contract.Topic.names == topics)
    }
}

/// The contract's lines, which also go to the unified log: they name kinds
/// and ids, never what the person typed, copied or selected.
@MainActor
@Suite struct ContractLogTests {
    init() { NotedLines.shared.start() }

    @Test func theUnifiedLogsNames() {
        #expect(ContractLog.subsystem == "app.offlane.launcher")
        #expect(ContractLog.category == "contract")
    }

    /// A decoding error says where, not the value that didn't fit.
    @Test func anErrorIsSaidWithoutItsValue() throws {
        let secret = "my secret selection"
        let bytes = Data(#"{"selection":{"text":"my secret selection"}}"#.utf8)
        do {
            _ = try JSONDecoder().decode([String: [String: Int]].self, from: bytes)
            Issue.record("decoded")
        } catch {
            let said = ContractLog.describe(error)
            #expect(said == "a value of the wrong type at selection.text")
            #expect(!said.contains(secret))
        }
        let corrupted = DecodingError.dataCorrupted(.init(
            codingPath: [AnyCodingKey("effects"), AnyCodingKey(intValue: 0)!],
            debugDescription: "Cannot initialize Kind from invalid String value \(secret)"))
        #expect(ContractLog.describe(corrupted) == "a value that didn't fit at effects.[0]")
        #expect(ContractLog.describe(CoreCallError.core(CoreError(code: -32000, message: secret))) == "the core answered -32000")
        #expect(ContractLog.describe(CoreCallError.badAnswer(secret)) == "the core's answer didn't fit")
    }

    /// Effects the core asks for are noted by kind and id as they come and
    /// as they are carried out; what they carry isn't.
    @Test func effectsAskedForAreNotedByKind() async {
        let rig = await DriverRig(.effectsTour)
        let id = "log-\(UUID().uuidString.prefix(8))"
        let secret = "clipboard \(UUID().uuidString)"
        let asked = Contract.LauncherScreenRequestEffects(id: id, effects: [.copy(Contract.EffectCopy(text: secret))])
        let answer = await rig.core.ask(.effects(asked))
        #expect(answer?.objectValue?["ok"] == .bool(true))
        #expect(NotedLines.shared.any(containing: "the core asked for copy (\(id))"))
        #expect(NotedLines.shared.any(containing: "carried out copy (\(id)): done"))
        #expect(!NotedLines.shared.any(containing: secret))
        await rig.close()
    }

    /// Losing the screen to another connection is noted: the core's
    /// requests, a run's of this panel too, go there from then on.
    @Test func losingTheScreenIsNoted() async {
        let rig = await DriverRig(.effectsTour)
        await rig.core.send(topic: "launcher:detached")
        await rig.until("noted") {
            NotedLines.shared.any(containing: "another connection is Offlane's screen now")
        }
        await rig.close()
    }
}

@Suite struct ContractWireTests {
    @Test func everyNameIsOneTheWireCarries() {
        for name in Contract.Methods.names + [Contract.Connection.helloMethod, Contract.Connection.subscribeMethod] {
            #expect(Wire.isMethodName(name), "\(name)")
        }
        #expect(Set(Contract.Methods.names).count == Contract.Methods.names.count)
    }

    @Test func aCallGoesOutAsARequestTheCoreReads() throws {
        typealias Search = Contract.Methods.Search
        let params = try Contract.params(Search.Params(requestId: 7, query: "saf"))
        let frame = try WireCodec.encode(.request(WireRequest(id: 1, method: Search.name, params: params)))
        var reader = MessageReader(side: .core)
        guard case .request(let request) = try reader.push(frame).first else {
            Issue.record("not read as a request")
            return
        }
        let read = try request.params!.decode(Search.Params.self)
        #expect(read.requestId == 7)
        #expect(read.query == "saf")
        #expect(try Contract.params(Contract.Nothing()) == nil)
        let state = WireRequest(id: 2, method: Contract.Methods.State.name, params: try Contract.params(Contract.Methods.State.Params()))
        #expect(JSONText.string(WireMessage.request(state).json) == #"{"jsonrpc":"2.0","id":2,"method":"launcher.state"}"#)
    }

    @Test func anAnswerIsReadAsTheMethodsResult() throws {
        let answer: JSONValue = ["jsonrpc": "2.0", "id": 3, "result": [["id": "open", "title": "Open", "group": "main", "shortcut": "↵"]]]
        var reader = MessageReader(side: .client)
        guard case .response(let response) = try reader.push(try WireCodec.encode(json: answer)).first,
              case .result(let result) = response.outcome
        else {
            Issue.record("not an answer")
            return
        }
        let actions = try result.decode(Contract.Methods.Actions.Result.self)
        #expect(actions.first?.id == .open)
        #expect(actions.first?.group == .main)
    }
}
