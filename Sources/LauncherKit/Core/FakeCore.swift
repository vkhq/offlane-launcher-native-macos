import Foundation

/// What a fake core answers: scripted per query, per row's ⌘K list and per
/// action, with events and delays. Made from a recorded reference state
/// (`FakeScenario(recorded:)`) or written by hand for a test.
public struct FakeScenario: Sendable, Equatable {
    /// An event sent once its topic is followed (or unasked, for `lagged`).
    public struct Event: Sendable, Equatable {
        public var topic: String
        public var data: JSONValue
        /// After `subscribe` is answered, wait this long (ms) first.
        public var afterMs: Int

        public init(topic: String, data: JSONValue = .null, afterMs: Int = 0) {
            self.topic = topic
            self.data = data
            self.afterMs = afterMs
        }
    }

    /// A later part of a search's answer, sent as an event after the answer.
    public struct Chunk: Sendable, Equatable {
        /// After the answer is sent, wait this long (ms) first.
        public var afterMs: Int
        /// The whole answer as it is then (its seq and part are set when sent).
        public var search: SearchAnswer

        public init(afterMs: Int, search: SearchAnswer) {
            self.afterMs = afterMs
            self.search = search
        }
    }

    /// What showing the panel finds: the search for no text, and what
    /// `launcher.state` says of the panel (what was typed before, how long
    /// a destructive action waits for its second press).
    public struct Shown: Sendable, Equatable {
        public var search: SearchAnswer
        public var past: [String]
        public var confirmMs: Int
        /// The sets of ⌃ keys that move the selection.
        public var moveKeys: Contract.MoveKeys
        /// What Esc does with something typed.
        public var escapeKey: Contract.LauncherSettingsStateEscapeKey
        public var interfaceSize: Contract.LauncherSettingsStateInterfaceSize
        public var slimStart: Bool
        /// The first-run walkthrough's step, while it isn't done.
        public var walkthrough: Contract.Walkthrough?
        /// What the walkthrough's button leads to, by the step it is
        /// pressed on; a step not here ends the walkthrough.
        public var walkNext: [String: Contract.Walkthrough]
        /// `launcher.shown` says the panel's place was kept.
        public var kept: Bool

        public init(
            search: SearchAnswer = SearchAnswer(), past: [String] = [], confirmMs: Int = 2000,
            moveKeys: Contract.MoveKeys = Contract.MoveKeys(ctrlNP: true, ctrlJK: false),
            escapeKey: Contract.LauncherSettingsStateEscapeKey = .clearFirst,
            interfaceSize: Contract.LauncherSettingsStateInterfaceSize = .default, slimStart: Bool = false,
            walkthrough: Contract.Walkthrough? = nil, walkNext: [String: Contract.Walkthrough] = [:], kept: Bool = false
        ) {
            self.search = search
            self.past = past
            self.confirmMs = confirmMs
            self.moveKeys = moveKeys
            self.escapeKey = escapeKey
            self.interfaceSize = interfaceSize
            self.slimStart = slimStart
            self.walkthrough = walkthrough
            self.walkNext = walkNext
            self.kept = kept
        }
    }

    /// What the core does after a run's answer, as the core does for a row
    /// that needs the person or the app in front: asks the screen to choose
    /// or for the selection, then has it carry out effects made with what
    /// came back (`{chosen}`: the app or first path chosen; `{selection}`,
    /// and `{selection:url}` encoded for a URL's query).
    public struct Follow: Sendable, Equatable {
        public enum Ask: Sendable, Equatable {
            case choose(Contract.LauncherChoice)
            case selection
        }

        public var ask: Ask
        /// The effects, as JSON so their strings can hold what came back.
        public var then: [JSONValue]

        public init(ask: Ask, then: [Contract.Effect]) {
            self.ask = ask
            self.then = then.map { (try? JSONValue(encoding: $0)) ?? .null }
        }
    }

    /// What the core does that needs Accessibility, which it holds: posting
    /// keys, reading the selection, saying whether Offlane is allowed.
    public struct Access: Sendable, Equatable {
        /// Whether Offlane is allowed; nothing is posted or read if not.
        public var trusted: Bool
        /// Asking (`ask: true`) allows it, as the person allowing it in
        /// System Settings would.
        public var allowsWhenAsked: Bool
        /// What `launcher.selectedText` answers, for any app; nil, it
        /// doesn't say.
        public var selected: String?

        public init(trusted: Bool = false, allowsWhenAsked: Bool = false, selected: String? = nil) {
            self.trusted = trusted
            self.allowsWhenAsked = allowsWhenAsked
            self.selected = selected
        }
    }

    /// What would stop if Offlane quit now (`core.quit`): with none, it
    /// quits when asked; with some, only when forced.
    public struct Work: Sendable, Equatable {
        public var jobs: Int
        public var downloads: Int

        public init(jobs: Int = 0, downloads: Int = 0) {
            self.jobs = jobs
            self.downloads = downloads
        }
    }

    public var name: String
    /// `hello` is answered "unauthenticated" instead.
    public var refuseHello: Bool
    /// A packaged core's check: `hello` must carry the proof of the
    /// challenge under this secret, or it is refused as the core refuses it.
    public var launcherSecret: [UInt8]?
    /// Search answers by what is typed; anything else finds nothing.
    public var searches: [String: SearchAnswer]
    /// Later parts of a search's answer, by what is typed, in order.
    public var chunks: [String: [Chunk]]
    /// Before answering a search for this text, wait this long (ms): in
    /// place of the method's delay.
    public var searchDelays: [String: Int]
    /// What showing finds; nil: the search for no text, nothing typed before.
    public var shown: Shown?
    /// `launcher.actions`, by item id.
    public var actions: [String: [Contract.ActionDescriptor]]
    /// What `launcher.run` answers, by `"<item id> <action>"` or
    /// `"<item id>"`, used in turn, the last then repeated; otherwise done
    /// and hide. Each is a `RunAnswer` (`{ value, effects }`) or a bare
    /// `RunResult`, answered with no effects.
    public var runs: [String: [JSONValue]]
    /// What `launcher.dragOut` drags, by item id; otherwise nothing.
    public var drags: [String: [String]]
    /// What `launcher.undo` answers (the note it says), in turn, the last
    /// then repeated; none: "", nothing to undo.
    public var undo: [String]
    /// What the methods of the core's views answer (`launcher.viewSearch`,
    /// `launcher.gridSearch`, `launcher.submitForm`, `launcher.resolveForm`, `launcher.formTool`), by
    /// `"<method> <view id> <query, text or tool>"`, `"<method> <view id>"` or
    /// `"<method>"`, used in turn, the last then repeated. A search not
    /// found finds nothing; a form not found is done and hides; a form's
    /// tool not found answers no text.
    public var views: [String: [JSONValue]]
    /// Before answering a method, wait this long (ms).
    public var delays: [String: Int]
    /// Sent once their topics are followed.
    public var events: [Event]
    /// What `launcher.settings.get` answers at first; the fake core then
    /// keeps them, changed as asked. Nil: the settings methods fail, and
    /// attaching asks nothing of the screen.
    public var settings: Contract.LauncherSettingsState?
    /// What `launcher.menu` answers at first; pausing clipboard history and
    /// cancelling timers change it.
    public var menu: Contract.LauncherMenu?
    /// What the core carries out when an item's hotkey is pressed
    /// (`launcher.hotkeyPressed`), by accelerator: the effects it asks the
    /// screen for.
    public var hotkeys: [String: [Contract.Effect]]
    /// What `launcher.pillOf` answers, by run id, in turn, the last then
    /// repeated; none: null, the run has gone.
    public var pills: [String: [Contract.PillView?]]
    /// What follows a run's answer, by the key its answer was found by.
    public var follows: [String: Follow]
    /// What the core has carried out part way through a run, before it
    /// answers, by the key its answer is found by: asked of the screen on
    /// `launcher:screen` (as the core's snippets hide the panel before
    /// reading the selection), the run answered only once the screen says
    /// it was carried out, or the wait for that runs out.
    public var during: [String: [Contract.Effect]]
    /// What `launcher.holdFiles`, `launcher.holdLink` and `launcher.hold`
    /// (a row's file, ⇥) hold, said on `launcher:held` too (a hold's answer
    /// has it); nil: nothing is, and `launcher.hold` is refused, as the
    /// core refuses a folder. `launcher.release` lets go of it.
    public var held: Contract.HeldState?
    /// What `launcher.postKeys`, `launcher.selectedText` and
    /// `launcher.accessibility` find.
    public var access: Access
    /// What is running that quitting would stop.
    public var work: Work
    /// What `launcher.icons` answers, by key (a `data:` URL each); a key
    /// not here has none, and is left out of the answer.
    public var icons: [String: String]

    public init(
        name: String, refuseHello: Bool = false,
        searches: [String: SearchAnswer] = [:], chunks: [String: [Chunk]] = [:],
        searchDelays: [String: Int] = [:], shown: Shown? = nil,
        actions: [String: [Contract.ActionDescriptor]] = [:],
        runs: [String: [JSONValue]] = [:], drags: [String: [String]] = [:], undo: [String] = [],
        views: [String: [JSONValue]] = [:], delays: [String: Int] = [:], events: [Event] = [],
        settings: Contract.LauncherSettingsState? = nil, menu: Contract.LauncherMenu? = nil,
        hotkeys: [String: [Contract.Effect]] = [:], pills: [String: [Contract.PillView?]] = [:],
        follows: [String: Follow] = [:], during: [String: [Contract.Effect]] = [:], held: Contract.HeldState? = nil, launcherSecret: [UInt8]? = nil,
        access: Access = Access(), work: Work = Work(), icons: [String: String] = [:]
    ) {
        self.name = name
        self.refuseHello = refuseHello
        self.launcherSecret = launcherSecret
        self.searches = searches
        self.chunks = chunks
        self.searchDelays = searchDelays
        self.shown = shown
        self.actions = actions
        self.runs = runs
        self.drags = drags
        self.undo = undo
        self.views = views
        self.delays = delays
        self.events = events
        self.settings = settings
        self.menu = menu
        self.hotkeys = hotkeys
        self.pills = pills
        self.follows = follows
        self.during = during
        self.held = held
        self.access = access
        self.work = work
        self.icons = icons
    }
}

/// A stand-in for the core that speaks exactly its schema (core release
/// 1.5.0, `Contract.schemaJSON`): frames, JSON-RPC, the `challenge`,
/// `hello`, `subscribe` and `cancel`, events by topic, the launcher's
/// methods answered from a scenario, and the screen (`launcher.attach`,
/// `launcher:screen` and the screen's answers). Every message it reads and
/// writes is held to the schema; what doesn't fit is kept in `problems`.
/// Served in process over a memory channel (unit tests, fixture mode) or
/// over a Unix socket (the app's tests).
public actor FakeCore {
    public private(set) var scenario: FakeScenario

    private struct Peer {
        let channel: any ByteChannel
        let connection: String
        var nonce = ""
        var greeted = false
        var topics: Set<String> = []
        var seen = SchemaCheck.Conversation()
        /// The connection's search still to answer, by request id.
        var searching: Int?
    }

    private var peers: [ObjectIdentifier: Peer] = [:]
    /// The connection that is the screen, if any.
    private var screen: ObjectIdentifier?
    private var connectionCount = 0
    private var turns: [String: Int] = [:]
    private var cancelled: Set<Int> = []
    private var asking: [String: CheckedContinuation<JSONValue?, Never>] = [:]
    private var askCount = 0
    private var following: [Int: FakeScenario.Follow] = [:]

    /// Every request and notification the launcher sent, in order.
    public private(set) var received: [WireMessage] = []
    /// What didn't fit the schema, of what was read or written.
    public private(set) var problems: [String] = []
    /// The settings as the launcher changed them.
    public private(set) var settings: Contract.LauncherSettingsState?
    /// The walkthrough's step once its button or Skip was pressed.
    private var walkthrough: Contract.Walkthrough?
    private var walked = false
    /// The menu as pausing clipboard history and cancelling timers changed it.
    public private(set) var menu: Contract.LauncherMenu?
    /// What the screen told with `launcher.context`, merged.
    public private(set) var context = Contract.LauncherScreenContext()
    /// The keys posted for the launcher (`launcher.postKeys`), in order.
    public private(set) var posted: [PostedKeys] = []
    /// The calls to `launcher.postKeys`: how many keys each carried, and
    /// whether in the list form.
    public private(set) var postCalls: [(count: Int, list: Bool)] = []
    /// `core.quit` as asked: whether each was forced.
    public private(set) var quitAsks: [Bool] = []
    /// Whether it has said `core:quitting`, as it does once it stops.
    public private(set) var quitting = false
    /// The processes whose selection was asked for (`launcher.selectedText`).
    public private(set) var selectionAsked: [Int] = []
    /// How many times `launcher.accessibility` was asked to ask macOS.
    public private(set) var accessibilityAsks = 0
    /// What the screen answered to what a run had carried out part way
    /// through (`FakeScenario.during`), in order: the params of
    /// `launcher.carriedOut`, nil if none came in time. Each is recorded
    /// before the run answers.
    public private(set) var duringAnswers: [JSONValue?] = []
    /// How long a screen's answer is waited for.
    public var answerWait: Duration = .seconds(5)

    public init(scenario: FakeScenario) {
        self.scenario = scenario
        settings = scenario.settings
        menu = scenario.menu
    }

    /// Changes what it answers from now on, as the core's answers change
    /// (a pin, another app in front).
    public func change(_ edit: @Sendable (inout FakeScenario) -> Void) {
        edit(&scenario)
    }

    /// Changes the settings as something else would (⌘K's Set Hotkey, the
    /// other window), and says so on `launcher:settings`.
    public func changeSettings(_ change: @Sendable (inout Contract.LauncherSettingsState) -> Void) {
        guard var now = settings else { return }
        change(&now)
        settings = now
        publish(.settings(now))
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
        connectionCount += 1
        let connection = "fake-\(connectionCount)"
        peers[key] = Peer(channel: channel, connection: connection)
        defer {
            peers[key] = nil
            if screen == key { screen = nil }
        }
        let nonce = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        peers[key]?.nonce = nonce
        write(.notification(WireNotification(
            method: Contract.Connection.challengeMethod,
            params: encodedValue(Contract.Challenge(nonce: nonce, connection: connection)))), to: key)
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
                for message in incoming { take(message, from: key) }
            }
        } catch {}
        channel.close()
    }

    /// How many connections are open now.
    public var openConnections: Int { peers.count }

    /// Whether a connection is the screen now.
    public var hasScreen: Bool { screen != nil }

    /// Closes every connection, as a core that stopped would.
    public func dropAll() {
        for peer in peers.values { peer.channel.close() }
        peers = [:]
        screen = nil
    }

    /// Sends an event to every connection that follows its topic (`lagged`
    /// goes to every connection).
    public func send(topic: String, data: JSONValue = .null) {
        for key in peers.keys { send(topic: topic, data: data, to: key) }
    }

    /// Sends one of the schema's topics.
    public func publish(_ topic: Contract.Topic) {
        send(topic: topic.name, data: (try? topic.data) ?? .null)
    }

    /// Asks the screen something on `launcher:screen` and waits for its
    /// answer (the params of `launcher.hotkeyResult`, `launcher.chosen`,
    /// `launcher.context` or `launcher.carriedOut` naming the request's id);
    /// nil if there is no screen, the request needs no answer, or none came
    /// in time.
    @discardableResult
    public func ask(_ request: Contract.LauncherScreenRequest) async -> JSONValue? {
        guard let screen else { return nil }
        let id: String?
        switch request {
        case .holdHotkey(let r): id = r.id
        case .registerHotkey(let r): id = r.id
        case .choose(let r): id = r.id
        case .selection(let r): id = r.id
        case .effects(let r): id = r.id
        default: id = nil
        }
        guard let id else {
            send(topic: "launcher:screen", data: (try? Contract.Topic.screen(request).data) ?? .null, to: screen)
            return nil
        }
        let wait = answerWait
        return await withCheckedContinuation { (continuation: CheckedContinuation<JSONValue?, Never>) in
            asking[id] = continuation
            send(topic: "launcher:screen", data: (try? Contract.Topic.screen(request).data) ?? .null, to: screen)
            Task {
                try? await Task.sleep(for: wait)
                self.answered(id, nil)
            }
        }
    }

    /// How long a screen's answer is waited for, from now on.
    public func setAnswerWait(_ wait: Duration) {
        answerWait = wait
    }

    /// A new id for a request to the screen.
    public func nextAskId() -> String {
        askCount += 1
        return "ask-\(askCount)"
    }

    /// Methods the launcher called, in order.
    public var methods: [String] {
        received.compactMap {
            if case .request(let r) = $0 { return r.method }
            if case .notification(let n) = $0 { return n.method }
            return nil
        }
    }

    // MARK: - Reading and writing

    private func take(_ incoming: Incoming, from key: ObjectIdentifier) {
        let message: WireMessage
        switch incoming {
        case .request(let request): message = .request(request)
        case .notification(let notification): message = .notification(notification)
        case .response(let response): message = .response(response)
        case .binary: return
        }
        check(message, fromClient: true, on: key)
        switch message {
        case .request(let request):
            received.append(message)
            if request.method == Contract.Methods.NativeSearch.name {
                // As the core: a later search from the same connection
                // stops the one before.
                if let before = peers[key]?.searching { supersede(before, on: key) }
                peers[key]?.searching = request.id
            }
            var delay = scenario.delays[request.method] ?? 0
            if request.method == Contract.Methods.NativeSearch.name,
               let text = request.params?.objectValue?["text"]?.stringValue,
               let own = scenario.searchDelays[text] {
                delay = own
            }
            Task {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                await self.answer(request, from: key)
            }
        case .notification(let notification):
            received.append(message)
            if notification.method == Contract.Connection.cancelMethod,
               let id = notification.params?.objectValue?["id"]?.safeInteger {
                if peers[key]?.searching == id {
                    supersede(id, on: key)
                } else {
                    cancelled.insert(id)
                }
            }
        default:
            break
        }
    }

    private func check(_ message: WireMessage, fromClient: Bool, on key: ObjectIdentifier) {
        guard var peer = peers[key] else { return }
        let found = SchemaCheck.core.problems(message, fromClient: fromClient, seen: &peer.seen)
        peers[key] = peer
        problems += found.map { "\(fromClient ? "launcher" : "core"): \($0)" }
    }

    private func write(_ message: WireMessage, to key: ObjectIdentifier) {
        guard let peer = peers[key] else { return }
        check(message, fromClient: false, on: key)
        guard let bytes = try? WireCodec.encode(message) else { return }
        try? peer.channel.send(bytes)
    }

    private func send(topic: String, data: JSONValue, to key: ObjectIdentifier) {
        guard let peer = peers[key] else { return }
        guard topic == "lagged" || peer.topics.contains(topic) else { return }
        write(.notification(WireNotification(
            method: Contract.Connection.eventMethod, params: ["topic": .string(topic), "data": data])), to: key)
    }

    /// Stops the search asked as `id`, as the core does for a later search
    /// or a cancel: answered at once, `superseded`, no rows, seq -1; its
    /// own answer and later parts never come.
    private func supersede(_ id: Int, on key: ObjectIdentifier) {
        cancelled.insert(id)
        if peers[key]?.searching == id { peers[key]?.searching = nil }
        let stopped = SearchAnswer(seq: -1, part: 0, done: true, superseded: true)
        guard let value = try? JSONValue(encoding: stopped) else { return }
        write(.response(WireResponse(id: id, result: value)), to: key)
    }

    private func answer(_ request: WireRequest, from key: ObjectIdentifier) async {
        let outcome = await result(for: request, from: key)
        if cancelled.contains(request.id) { return }
        if peers[key]?.searching == request.id { peers[key]?.searching = nil }
        let response: WireResponse
        switch outcome {
        case .success(let value): response = WireResponse(id: request.id, result: value)
        case .failure(let error): response = WireResponse(id: request.id, error: error)
        }
        write(.response(response), to: key)
        guard case .success = outcome else { return }
        switch request.method {
        case Contract.Methods.NativeSearch.name:
            sendChunks(for: request, to: key)
        case Contract.Connection.subscribeMethod:
            for event in scenario.events {
                Task {
                    if event.afterMs > 0 { try? await Task.sleep(for: .milliseconds(event.afterMs)) }
                    await self.send(topic: event.topic, data: event.data, to: key)
                }
            }
        case Contract.Methods.Attach.name:
            Task { await self.attached() }
        case Contract.Methods.Run.name:
            if let follow = following.removeValue(forKey: request.id) {
                Task { await self.carryOut(follow) }
            }
        default:
            break
        }
    }

    /// A search's later parts, each after its pause, unless the search is
    /// cancelled meanwhile.
    private func sendChunks(for request: WireRequest, to key: ObjectIdentifier) {
        let params = request.params?.objectValue ?? [:]
        let text = params["text"]?.stringValue ?? ""
        let seq = params["seq"]?.safeInteger ?? 0
        guard let chunks = scenario.chunks[text], !chunks.isEmpty else { return }
        let id = request.id
        Task {
            for (index, chunk) in chunks.enumerated() {
                if chunk.afterMs > 0 { try? await Task.sleep(for: .milliseconds(chunk.afterMs)) }
                guard await self.sendChunk(
                    chunk.search, seq: seq, part: index + 1, done: index == chunks.count - 1, request: id, to: key)
                else { return }
            }
        }
    }

    private func sendChunk(
        _ search: SearchAnswer, seq: Int, part: Int, done: Bool, request id: Int, to key: ObjectIdentifier
    ) -> Bool {
        if cancelled.contains(id) { return false }
        var search = search
        search.seq = seq
        search.part = part
        search.done = done
        send(topic: SearchAnswer.topic, data: encodedValue(search), to: key)
        return true
    }

    /// The connection became the screen: as the core does, it is told the
    /// settings and asked to turn on and hold the hotkeys.
    private func attached() async {
        guard let now = settings else { return }
        publish(.settings(now))
        await ask(now.enabled ? .turnOn(.init()) : .turnOff(.init()))
        guard now.enabled else { return }
        let held = await ask(.holdHotkey(.init(id: nextAskId(), accelerator: now.hotkey)))
        if let ok = held?.objectValue?["ok"]?.boolValue, ok != settings?.hotkeyOk {
            settings?.hotkeyOk = ok
            if let changed = settings { publish(.settings(changed)) }
        }
        for binding in now.bindings {
            guard let hotkey = binding.hotkey, !hotkey.isEmpty else { continue }
            await ask(.registerHotkey(.init(id: nextAskId(), accelerator: hotkey)))
        }
    }

    /// What follows a run: the screen asked, then the effects made with
    /// its answer.
    private func carryOut(_ follow: FakeScenario.Follow) async {
        var values: [String: String] = [:]
        switch follow.ask {
        case .choose(let choice):
            let chosen = await ask(.choose(.init(id: nextAskId(), choice: choice)))?.objectValue ?? [:]
            guard chosen["cancelled"]?.boolValue != true else { return }
            values["{chosen}"] = chosen["app"]?.stringValue ?? chosen["paths"]?.arrayValue?.first?.stringValue ?? ""
        case .selection:
            let said = await ask(.selection(.init(id: nextAskId())))
            let text = said?.objectValue?["selection"]?.objectValue?["text"]?.stringValue ?? ""
            var query = CharacterSet.urlQueryAllowed
            query.remove(charactersIn: "&=+?#")
            values["{selection:url}"] = text.addingPercentEncoding(withAllowedCharacters: query) ?? ""
            values["{selection}"] = text
        }
        func fill(_ value: JSONValue) -> JSONValue {
            switch value {
            case .string(var text):
                for (name, said) in values { text = text.replacingOccurrences(of: name, with: said) }
                return .string(text)
            case .array(let items): return .array(items.map(fill))
            case .object(let object): return .object(JSONObject(object.map { ($0.key, fill($0.value)) }))
            default: return value
            }
        }
        let effects = follow.then.map { Contract.Effect(fill($0)) }
        await ask(.effects(.init(id: nextAskId(), effects: effects)))
    }

    private func answered(_ id: String, _ params: JSONValue?) {
        asking.removeValue(forKey: id)?.resume(returning: params)
    }

    // MARK: - Answers

    private func result(for request: WireRequest, from key: ObjectIdentifier) async -> Result<JSONValue, CoreError> {
        let params = request.params?.objectValue ?? [:]
        let text = { (name: String) in params[name]?.stringValue ?? "" }
        if request.method == Contract.Connection.helloMethod {
            if scenario.refuseHello {
                return .failure(CoreError(code: ErrorCode.unauthenticated, message: "This launcher wasn't recognised."))
            }
            if let secret = scenario.launcherSecret, let peer = peers[key] {
                let expected = try? LauncherProof.proof(
                    secret: secret, challenge: Contract.Challenge(nonce: peer.nonce, connection: peer.connection))
                guard let expected, params["proof"]?.stringValue == expected, params["build"]?.stringValue == "packaged" else {
                    return .failure(CoreError(code: ErrorCode.unauthenticated, message: "This client couldn't prove it is Offlane."))
                }
            }
            peers[key]?.greeted = true
            return encoded(Contract.Welcome(
                protocol: Contract.protocolRange.upperBound, core: Contract.coreVersion,
                principal: Contract.PrincipalInfo(kind: .launcher, name: "Offlane"),
                scopes: [.launcher], connection: peers[key]?.connection ?? ""))
        }
        guard peers[key]?.greeted == true else {
            return .failure(CoreError(code: ErrorCode.unauthenticated, message: "Say hello first."))
        }
        switch request.method {
        case Contract.Connection.subscribeMethod, Contract.Connection.unsubscribeMethod:
            let topics = params["topics"]?.arrayValue?.compactMap(\.stringValue) ?? []
            if let refused = topics.first(where: { !Contract.Topic.names.contains($0) }) {
                return .failure(CoreError(code: ErrorCode.forbidden, message: "This connection may not follow \(refused)."))
            }
            if request.method == Contract.Connection.subscribeMethod {
                peers[key]?.topics.formUnion(topics)
            } else {
                peers[key]?.topics.subtract(topics)
            }
            return encoded(Contract.Connection.Topics(topics: (peers[key]?.topics ?? []).sorted()))
        case Contract.Methods.NativeSearch.name:
            // Nothing typed finds what showing finds, unless said otherwise.
            let typed = text("text")
            var found = scenario.searches[typed]
                ?? (typed.isEmpty ? scenario.shown?.search : nil) ?? SearchAnswer()
            found.seq = params["seq"]?.safeInteger ?? 0
            found.part = 0
            if let chunks = scenario.chunks[typed], !chunks.isEmpty { found.done = false }
            return encoded(found)
        case Contract.Methods.Icons.name:
            let keys = (params["keys"]?.arrayValue ?? []).compactMap(\.stringValue)
            var found: [String: String] = [:]
            for key in keys { if let url = scenario.icons[key] { found[key] = url } }
            return encoded(found)
        case Contract.Methods.Attach.name:
            if let screen, screen != key { send(topic: "launcher:detached", data: .null, to: screen) }
            screen = key
            return .success(.null)
        case Contract.Methods.State.name:
            let shown = scenario.shown ?? FakeScenario.Shown()
            return encoded(Contract.LauncherState(
                enabledExternal: [], ready: [], cantRun: [:], frecency: [:], affinity: [:], aliases: [:],
                quicklinks: [], locale: "en", numbers: Contract.NumberStyle(decimal: ".", group: ","),
                clipboardHistory: settings?.clipboardHistory.enabled ?? false,
                pins: Contract.PinState(pinned: [], hidden: []),
                returnOnFile: settings?.returnOnFile ?? .open, confirmMs: shown.confirmMs,
                moveKeys: settings?.moveKeys ?? shown.moveKeys, escapeKey: settings?.escapeKey ?? shown.escapeKey,
                interfaceSize: settings?.interfaceSize ?? shown.interfaceSize,
                slimStart: settings?.slimStart ?? shown.slimStart, matchStrictness: .default,
                noMatchRows: Contract.NoMatchRows(order: [], hidden: []), past: shown.past,
                hints: [], walkthrough: walked ? walkthrough : shown.walkthrough))
        case Contract.Methods.Shown.name:
            return encoded(Contract.ShownAnswer(kept: scenario.shown?.kept ?? false))
        case Contract.Methods.WalkthroughNext.name:
            walked = true
            walkthrough = scenario.shown?.walkNext[text("from")]
            return encoded(walkthrough)
        case Contract.Methods.WalkthroughSkip.name:
            walked = true
            walkthrough = nil
            return .success(.null)
        case Contract.Methods.Actions.name:
            // The core finds actions for what is typed its own way; here,
            // those whose name holds it.
            let listed = scenario.actions[text("itemId")] ?? []
            let typed = text("filter").lowercased()
            return encoded(typed.isEmpty ? listed : listed.filter { $0.title.lowercased().contains(typed) })
        case Contract.Methods.Run.name:
            let id = text("itemId")
            let keys = ["\(id) \(text("action"))", id]
            if let use = keys.first(where: { scenario.runs[$0]?.isEmpty == false }), let follow = scenario.follows[use] {
                following[request.id] = follow
            }
            if let use = keys.first(where: { scenario.during[$0]?.isEmpty == false }), let effects = scenario.during[use] {
                let asked = Contract.LauncherScreenRequestEffects(id: nextAskId(), effects: effects)
                duringAnswers.append(await ask(.effects(asked)))
            }
            guard let answer = next(from: scenario.runs, keys: keys) else {
                return encoded(Contract.RunAnswer(value: .done(Contract.RunDone(hide: true)), effects: []))
            }
            return .success(answer.objectValue?["value"] != nil ? answer : ["value": answer, "effects": []])
        case Contract.Methods.HoldFiles.name, Contract.Methods.HoldLink.name:
            let held = scenario.held
            publish(.held(held))
            return request.method == Contract.Methods.HoldFiles.name ? encoded(held) : .success(.null)
        case Contract.Methods.JobAction.name:
            // A card's button: its answer is `runs["job <id> <action>"]`,
            // else nothing to carry out.
            let key = "job \(text("id")) \(text("action"))"
            guard let answer = next(from: scenario.runs, keys: [key]) else {
                return encoded(Contract.JobActionAnswer(value: Contract.JobActionAnswerValue(), effects: []))
            }
            return .success(answer)
        case Contract.Methods.Hold.name:
            guard let held = scenario.held else {
                return .failure(CoreError(code: ErrorCode.failed, message: "Only a file can be held."))
            }
            publish(.held(held))
            return encoded(held)
        case Contract.Methods.Release.name:
            publish(.held(nil))
            return .success(.null)
        case Contract.Methods.DragOut.name:
            let files = scenario.drags[text("id")] ?? []
            let effects: [Contract.Effect] = files.isEmpty ? [] : [.dragOut(Contract.EffectDragOut(files: files))]
            return encoded(Contract.DragOutAnswer(effects: effects))
        case Contract.Methods.Undo.name:
            guard !scenario.undo.isEmpty else { return .success("") }
            let turn = turns["\tundo", default: 0]
            turns["\tundo"] = turn + 1
            return .success(.string(scenario.undo[min(turn, scenario.undo.count - 1)]))
        case Contract.Methods.ViewSearch.name, Contract.Methods.GridSearch.name, Contract.Methods.SubmitForm.name,
             Contract.Methods.ResolveForm.name, Contract.Methods.FormTool.name:
            let viewId = text("viewId")
            let said = params["query"]?.stringValue ?? params["text"]?.stringValue ?? params["tool"]?.stringValue
            let keys = [said.map { "\(request.method) \(viewId) \($0)" }, "\(request.method) \(viewId)", request.method]
            if let answer = next(from: scenario.views, keys: keys.compactMap { $0 }) { return .success(answer) }
            switch request.method {
            case Contract.Methods.ViewSearch.name, Contract.Methods.GridSearch.name: return .success([])
            case Contract.Methods.ResolveForm.name: return .success(.object([:]))
            case Contract.Methods.FormTool.name: return encoded(Contract.FormToolResultText(text: ""))
            default: return encoded(Contract.RunDone(hide: true))
            }
        case Contract.Methods.FileAccess.name:
            // A button of the view that asks for access to files: as the
            // scenario's views say (by "<method> <choice>", then the
            // method), else the files view with nothing to carry out.
            let keys = ["\(request.method) \(text("choice"))", request.method]
            if let answer = next(from: scenario.views, keys: keys) { return .success(answer) }
            return encoded(Contract.FileAccessReply(value: .files(Contract.FileAccessAnswerFiles()), effects: []))
        case Contract.Methods.PillOf.name:
            let runId = text("runId")
            guard let pills = scenario.pills[runId], !pills.isEmpty else { return .success(.null) }
            let turn = turns["\tpill \(runId)", default: 0]
            turns["\tpill \(runId)"] = turn + 1
            return encoded(pills[min(turn, pills.count - 1)])
        case Contract.Methods.Menu.name:
            return encoded(menu ?? Self.emptyMenu)
        case Contract.Methods.NextTimer.name:
            return .success(.null)
        case Contract.Methods.PauseClipboard.name, Contract.Methods.ResumeClipboard.name:
            if menu != nil {
                menu?.clipboard = request.method == Contract.Methods.PauseClipboard.name ? .paused : .on
            }
            publishMenu()
            return .success(.null)
        case Contract.Methods.CancelTimer.name:
            menu?.timers.removeAll { $0.id == text("id") }
            publishMenu()
            return .success(.null)
        case Contract.Methods.HotkeyPressed.name:
            if let effects = scenario.hotkeys[text("accelerator")] {
                let id = nextAskId()
                Task { await self.ask(.effects(.init(id: id, effects: effects))) }
            }
            return .success(.null)
        case Contract.Methods.HotkeyResult.name, Contract.Methods.Chosen.name, Contract.Methods.CarriedOut.name:
            answered(text("id"), request.params)
            return .success(.null)
        case Contract.Methods.Context.name:
            if let change = try? (request.params ?? .object([:])).decode(Contract.LauncherScreenContext.self) {
                merge(change)
                if let selection = change.selection {
                    answered(selection.id, request.params)
                }
            }
            return .success(.null)
        case Contract.Methods.PostKeys.name:
            // One key's name, or a list of them (up to 1024), answered
            // yes or no for one, how many for a list.
            guard let given = try? (request.params ?? .null).decode(Contract.PostKeysParams.self).keys
            else { return .failure(CoreError(code: ErrorCode.badParams, message: "Those keys aren't posted.")) }
            let list = given.arrayValue != nil
            let names = given.arrayValue ?? [given]
            let keys = names.compactMap { $0.stringValue.flatMap(PostedKeys.init(wire:)) }
            guard keys.count == names.count, !(list && keys.count > CoreAccess.maxKeys) else {
                return .failure(CoreError(code: ErrorCode.badParams, message: "Those keys aren't posted."))
            }
            postCalls.append((keys.count, list))
            guard scenario.access.trusted else {
                return encoded(Contract.PostKeysAnswer(posted: list ? .number(0) : .bool(false)))
            }
            posted += keys
            return encoded(Contract.PostKeysAnswer(posted: list ? .number(Double(keys.count)) : .bool(true)))
        case Contract.Methods.CoreQuit.name:
            let force = params["force"]?.boolValue == true
            quitAsks.append(force)
            let work = scenario.work
            if !force && (work.jobs > 0 || work.downloads > 0) {
                return encoded(Contract.QuitAnswer(stopped: false, jobs: Double(work.jobs), downloads: Double(work.downloads)))
            }
            // Said before it stops, to everyone following it.
            quitting = true
            publish(.coreQuitting([:]))
            return encoded(Contract.QuitAnswer(stopped: true))
        case Contract.Methods.SelectedText.name:
            guard let pid = params["pid"]?.safeInteger, pid > 0 else {
                return .failure(CoreError(code: ErrorCode.badParams, message: "No process."))
            }
            selectionAsked.append(pid)
            let text = scenario.access.trusted ? scenario.access.selected : nil
            return encoded(Contract.SelectedTextAnswer(text: text))
        case Contract.Methods.Accessibility.name:
            if params["ask"]?.boolValue == true && !scenario.access.trusted {
                accessibilityAsks += 1
                if scenario.access.allowsWhenAsked { scenario.access.trusted = true }
            }
            return encoded(Contract.AccessibilityAnswer(trusted: scenario.access.trusted))
        case Contract.Methods.Hidden.name, Contract.Methods.Searched.name,
             Contract.Methods.HoldHistory.name, Contract.Methods.Say.name, Contract.Methods.SettingsResetLearning.name:
            return .success(.null)
        case let method where method.hasPrefix("launcher.settings.") || method.hasPrefix("launcher.bindings.")
            || method.hasPrefix("launcher.pins.") || method.hasPrefix("launcher.excludedApps.")
            || method.hasPrefix("launcher.scripts.") || method.hasPrefix("launcher.permissions."):
            return await settingsAnswer(method, params)
        default:
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no \(request.method)."))
        }
    }

    private static let emptyMenu = Contract.LauncherMenu(downloads: [], timers: [], clipboard: .off)

    private func publishMenu() {
        let now = menu ?? Self.emptyMenu
        publish(.menu(Contract.LauncherMenuState(
            downloads: now.downloads, timers: now.timers, clipboard: now.clipboard,
            hotkey: now.hotkey, runs: now.runs, background: now.background, nextTimer: nil)))
    }

    private func merge(_ change: Contract.LauncherScreenContext) {
        if let value = change.visible { context.visible = value }
        if let value = change.canPaste { context.canPaste = value }
        if let value = change.pasteReady { context.pasteReady = value }
        if let value = change.trusted { context.trusted = value }
        if let value = change.openAtLogin { context.openAtLogin = value }
        if let value = change.menuBar { context.menuBar = value }
        if let value = change.firstPaint { context.firstPaint = value }
    }

    /// The next of a scripted list of answers, by the first key that has one.
    private func next(from answers: [String: [JSONValue]], keys: [String]) -> JSONValue? {
        guard let use = keys.first(where: { answers[$0]?.isEmpty == false }), let list = answers[use] else {
            return nil
        }
        let turn = turns[use, default: 0]
        turns[use] = turn + 1
        return list[min(turn, list.count - 1)]
    }

    /// The settings methods, on the settings this fake core keeps.
    private func settingsAnswer(_ method: String, _ params: JSONObject) async -> Result<JSONValue, CoreError> {
        guard var now = settings else {
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no settings."))
        }
        now.rejected = nil
        let text = { (key: String) in params[key]?.stringValue ?? "" }
        switch method {
        case Contract.Methods.SettingsGet.name:
            break
        case Contract.Methods.SettingsSet.name:
            guard let patch = try? JSONValue.object(params).decode(Contract.SettingsSetParams.self) else {
                return .failure(CoreError(code: ErrorCode.badParams, message: "Not a settings patch."))
            }
            if let hotkey = patch.hotkey, hotkey != now.hotkey, screen != nil {
                let held = await ask(.holdHotkey(.init(id: nextAskId(), accelerator: hotkey)))
                if held?.objectValue?["ok"]?.boolValue != true {
                    now.rejected = hotkey
                    var rest = patch
                    rest.hotkey = nil
                    Self.apply(rest, to: &now)
                    break
                }
                now.hotkeyOk = true
            }
            Self.apply(patch, to: &now)
        case Contract.Methods.BindingsRemove.name:
            now.bindings.removeAll { $0.itemId == text("itemId") }
        case Contract.Methods.PinsRemove.name:
            now.pins.removeAll { $0.id == text("id") }
        case Contract.Methods.ExcludedAppsRemove.name:
            now.clipboardHistory.excludedApps.removeAll { $0.bundleId == text("bundleId") }
        case Contract.Methods.ExcludedAppsAdd.name:
            let chosen = await ask(.choose(.init(id: nextAskId(), choice: .app)))
            if let path = chosen?.objectValue?["app"]?.stringValue {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                now.clipboardHistory.excludedApps.append(Contract.ExcludedApp(bundleId: "fake.\(name)", name: name))
            }
        case Contract.Methods.ScriptsChooseFolder.name:
            let chosen = await ask(.choose(.init(id: nextAskId(), choice: .scriptsFolder)))
            if let path = chosen?.objectValue?["paths"]?.arrayValue?.first?.stringValue { now.scriptsFolder = path }
        case Contract.Methods.ScriptsOpenFolder.name:
            if now.scriptsFolder == nil { now.scriptsFolder = "~/Library/Application Support/Offlane/Scripts" }
            settings = now
            publish(.settings(now))
            return encoded(Contract.ScriptsOpenFolderAnswer(value: now, effects: []))
        case Contract.Methods.ScriptsTurnOff.name:
            now.scriptsFolder = nil
            now.scripts.count = 0
        case Contract.Methods.SettingsResetDatabase.name:
            now.databaseProblem = nil
        case Contract.Methods.PermissionsRequest.name:
            return encoded(Contract.PermissionsRequestAnswer(effects: []))
        default:
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no \(method)."))
        }
        settings = now
        if method != Contract.Methods.SettingsGet.name { publish(.settings(now)) }
        return encoded(now)
    }

    /// A patch's fields set on the settings, as the core sets them.
    static func apply(_ patch: Contract.SettingsSetParams, to state: inout Contract.LauncherSettingsState) {
        if let value = patch.hotkey { state.hotkey = value }
        if let value = patch.returnOnFile { state.returnOnFile = value }
        if let value = patch.enabled { state.enabled = value }
        if let value = patch.useFinderSelection { state.useFinderSelection = value }
        if let value = patch.showInMenuBar { state.showInMenuBar = value }
        if let value = patch.showOn { state.showOn = value }
        if let value = patch.escapeKey { state.escapeKey = value }
        if let value = patch.interfaceSize { state.interfaceSize = value }
        if let value = patch.slimStart { state.slimStart = value }
        if let value = patch.faviconSource { state.faviconSource = value }
        if let value = patch.decimalSeparator { state.decimalSeparator = Contract.DecimalSetting(rawValue: value.rawValue) }
        if let value = patch.moveKeys?.ctrlNP { state.moveKeys.ctrlNP = value }
        if let value = patch.moveKeys?.ctrlJK { state.moveKeys.ctrlJK = value }
        if let value = patch.notifyRuns { state.notifyRuns = value }
        if let value = patch.saveResults { state.saveResults = value }
        if let value = patch.confirmSeconds { state.confirmSeconds = value }
        if let value = patch.justNow { state.justNow = value }
        if let value = patch.openAtLogin { state.openAtLogin = value ? .on : .off }
        if let value = patch.clipboardHistory?.enabled { state.clipboardHistory.enabled = value }
        if let value = patch.clipboardHistory?.retentionDays { state.clipboardHistory.retentionDays = value }
    }

    private func encodedValue(_ value: some Encodable) -> JSONValue {
        (try? JSONValue(encoding: value)) ?? .null
    }

    private func encoded(_ value: some Encodable) -> Result<JSONValue, CoreError> {
        do {
            return .success(try JSONValue(encoding: value))
        } catch {
            return .failure(CoreError(code: ErrorCode.failed, message: "The fake core couldn't write its answer."))
        }
    }
}
