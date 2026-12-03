import Foundation

/// What a fake core answers: scripted per query, per row's ⌘K list and per
/// action, with events and delays. Made from a recorded reference state
/// (`FakeScenario(recorded:)`) or written by hand for a test.
public struct FakeScenario: Codable, Sendable, Equatable {
    public struct Event: Codable, Sendable, Equatable {
        public var name: String
        public var payload: JSONValue
        /// After `subscribe` is answered, wait this long (ms) first.
        public var afterMs: Int

        public init(name: String, payload: JSONValue = .null, afterMs: Int = 0) {
            self.name = name
            self.payload = payload
            self.afterMs = afterMs
        }
    }

    public var name: String
    /// What `hello` answers; nil: `{ core: "fake", version }`.
    public var hello: JSONValue?
    /// `hello` is answered "unauthenticated" instead.
    public var refuseHello: Bool
    /// Search answers by what is typed; anything else finds nothing.
    public var searches: [String: LauncherAnswers.Search]
    /// ⌘K's lists by `"<item id>\t<filter>"`.
    public var actions: [String: LauncherAnswers.Actions]
    /// Run answers by `"<item id> <action>"` or `"<item id>"`, used in turn,
    /// the last then repeated; otherwise done and hide.
    public var runs: [String: [JSONValue]]
    /// Before answering a method, wait this long (ms).
    public var delays: [String: Int]
    /// Sent once events are subscribed to.
    public var events: [Event]

    public init(
        name: String, hello: JSONValue? = nil, refuseHello: Bool = false,
        searches: [String: LauncherAnswers.Search] = [:], actions: [String: LauncherAnswers.Actions] = [:],
        runs: [String: [JSONValue]] = [:], delays: [String: Int] = [:], events: [Event] = []
    ) {
        self.name = name
        self.hello = hello
        self.refuseHello = refuseHello
        self.searches = searches
        self.actions = actions
        self.runs = runs
        self.delays = delays
        self.events = events
    }

    public static func actionsKey(_ itemId: String, _ filter: String) -> String { "\(itemId)\t\(filter)" }
}

/// A stand-in for the core that speaks its protocol: frames, JSON-RPC,
/// `hello`, `subscribe`, `cancel`, events, and the launcher's methods
/// answered from a scenario. Served in process over a memory channel (unit
/// tests, fixture mode) or over a Unix socket (the app's tests).
public actor FakeCore {
    public let scenario: FakeScenario
    private var connections: [ObjectIdentifier: any ByteChannel] = [:]
    private var runsUsed: [String: Int] = [:]
    /// Every request and notification the launcher sent, in order.
    public private(set) var received: [WireMessage] = []
    private var cancelled: Set<Int> = []

    public init(scenario: FakeScenario) {
        self.scenario = scenario
    }

    /// A connection to this fake core in memory: the launcher's end.
    public func connectInMemory() -> any ByteChannel {
        let (client, server) = MemoryChannel.pair()
        Task { await self.serve(server) }
        return client
    }

    /// Serves one connection until it closes.
    public func serve(_ channel: any ByteChannel) async {
        let key = ObjectIdentifier(channel)
        connections[key] = channel
        defer { connections[key] = nil }
        var reader = MessageReader(side: .core)
        do {
            for try await chunk in channel.incoming {
                let incoming: [Incoming]
                do {
                    incoming = try reader.push(chunk)
                } catch {
                    channel.close()
                    return
                }
                for message in incoming { take(message, on: channel) }
            }
        } catch {}
        channel.close()
    }

    /// How many connections are open now.
    public var openConnections: Int { connections.count }

    /// Closes every connection, as a core that stopped would.
    public func dropAll() {
        for channel in connections.values { channel.close() }
        connections = [:]
    }

    /// Sends an event to every open connection.
    public func send(event name: String, payload: JSONValue = .null) {
        let params: JSONValue = ["name": .string(name), "payload": payload]
        for channel in connections.values { sendNotification(CoreNotice.eventMethod, params, on: channel) }
    }

    /// Methods the launcher called, in order.
    public var methods: [String] {
        received.compactMap {
            if case .request(let r) = $0 { return r.method }
            if case .notification(let n) = $0 { return n.method }
            return nil
        }
    }

    private func take(_ incoming: Incoming, on channel: any ByteChannel) {
        switch incoming {
        case .request(let request):
            received.append(.request(request))
            let delay = scenario.delays[request.method] ?? 0
            if delay == 0 {
                answer(request, on: channel)
            } else {
                Task {
                    try? await Task.sleep(for: .milliseconds(delay))
                    self.answer(request, on: channel)
                }
            }
        case .notification(let notification):
            received.append(.notification(notification))
            if notification.method == "cancel", let id = notification.params?.objectValue?["id"]?.safeInteger {
                cancelled.insert(id)
            }
        case .response, .binary:
            break
        }
    }

    private func answer(_ request: WireRequest, on channel: any ByteChannel) {
        if cancelled.remove(request.id) != nil { return }
        let outcome: Result<JSONValue, CoreError> = result(for: request)
        let response: WireResponse
        switch outcome {
        case .success(let value): response = WireResponse(id: request.id, result: value)
        case .failure(let error): response = WireResponse(id: request.id, error: error)
        }
        guard let bytes = try? WireCodec.encode(.response(response)) else { return }
        try? channel.send(bytes)
        if request.method == CoreConnection.subscribeMethod, case .success = outcome {
            for event in scenario.events {
                Task {
                    if event.afterMs > 0 { try? await Task.sleep(for: .milliseconds(event.afterMs)) }
                    self.sendNotification(
                        CoreNotice.eventMethod, ["name": .string(event.name), "payload": event.payload], on: channel
                    )
                }
            }
        }
    }

    private func sendNotification(_ method: String, _ params: JSONValue, on channel: any ByteChannel) {
        guard let bytes = try? WireCodec.encode(.notification(WireNotification(method: method, params: params))) else {
            return
        }
        try? channel.send(bytes)
    }

    private func result(for request: WireRequest) -> Result<JSONValue, CoreError> {
        let params = request.params?.objectValue ?? [:]
        switch request.method {
        case CoreHello.method:
            if scenario.refuseHello {
                return .failure(CoreError(code: ErrorCode.unauthenticated, message: "This launcher wasn't recognised."))
            }
            return .success(scenario.hello ?? ["core": "fake", "version": .string(LauncherKit.version)])
        case CoreConnection.subscribeMethod:
            return .success(.object([:]))
        case LauncherAnswers.searchMethod:
            let text = params["text"]?.stringValue ?? params["query"]?.stringValue ?? ""
            var found = scenario.searches[text] ?? LauncherAnswers.Search()
            found.seq = params["seq"]?.safeInteger ?? 0
            return encoded(found)
        case LauncherAnswers.actionsMethod:
            let id = params["itemId"]?.stringValue ?? ""
            let filter = params["filter"]?.stringValue ?? ""
            return encoded(scenario.actions[FakeScenario.actionsKey(id, filter)] ?? LauncherAnswers.Actions())
        case LauncherAnswers.runMethod:
            let id = params["itemId"]?.stringValue ?? ""
            let action = params["action"]?.stringValue
            let key = action.map { "\(id) \($0)" }
            guard let use = key.flatMap({ scenario.runs[$0] != nil ? $0 : nil }) ?? (scenario.runs[id] != nil ? id : nil),
                  let answers = scenario.runs[use], !answers.isEmpty
            else { return .success(["kind": "done", "hide": true]) }
            let turn = runsUsed[use, default: 0]
            runsUsed[use] = turn + 1
            return .success(answers[min(turn, answers.count - 1)])
        default:
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no \(request.method)."))
        }
    }

    private func encoded(_ value: some Encodable) -> Result<JSONValue, CoreError> {
        do {
            return .success(try JSONValue(encoding: value))
        } catch {
            return .failure(CoreError(code: ErrorCode.failed, message: "The fake core couldn't write its answer."))
        }
    }
}
