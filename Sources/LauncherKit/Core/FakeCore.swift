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

    /// A later part of a search's answer, sent as an event after the answer.
    public struct Chunk: Codable, Sendable, Equatable {
        /// After the answer is sent, wait this long (ms) first.
        public var afterMs: Int
        /// The whole answer as it is then (its seq and part are set when sent).
        public var search: LauncherAnswers.Search

        public init(afterMs: Int, search: LauncherAnswers.Search) {
            self.afterMs = afterMs
            self.search = search
        }
    }

    public var name: String
    /// What `hello` answers; nil: `{ core: "fake", version }`.
    public var hello: JSONValue?
    /// `hello` is answered "unauthenticated" instead.
    public var refuseHello: Bool
    /// Search answers by what is typed; anything else finds nothing.
    public var searches: [String: LauncherAnswers.Search]
    /// Later parts of a search's answer, by what is typed, in order.
    public var chunks: [String: [Chunk]]
    /// Before answering a search for this text, wait this long (ms): in
    /// place of the method's delay.
    public var searchDelays: [String: Int]
    /// What `launcher.shown` answers; nil: the search for no text.
    public var shown: LauncherAnswers.Shown?
    /// ⌘K's lists by `"<item id>\t<filter>"`.
    public var actions: [String: LauncherAnswers.Actions]
    /// Run answers by `"<item id> <action>"`, `"<item id> secondary"` (⌘↵)
    /// or `"<item id>"`, used in turn, the last then repeated; otherwise done
    /// and hide. A run an effect said comes next (with what was chosen or
    /// selected) is first looked for as `"<item id> <action> then"`, and
    /// `{chosen.app.path}`, `{chosen.app.name}`, `{chosen.folder}` and
    /// `{selection}` (`{selection:url}` encoded for a URL's query) in its
    /// strings are what came with it.
    public var runs: [String: [JSONValue]]
    /// What `launcher.drag` answers, by item id (a run's answer, its
    /// `dragOut` effect naming the files); otherwise nothing is dragged.
    public var drags: [String: JSONValue]
    /// What `launcher.undo` answers (the note it says), in turn, the last
    /// then repeated; none: null, nothing to undo.
    public var undo: [JSONValue]
    /// What the methods of the core's views answer (`launcher.viewSearch`,
    /// `launcher.submitForm`, `launcher.resolveForm`), by
    /// `"<method> <view id> <query or text>"`, `"<method> <view id>"` or
    /// `"<method>"`, used in turn, the last then repeated. A search not
    /// found finds nothing; a form not found is done and hides.
    public var views: [String: [JSONValue]]
    /// Before answering a method, wait this long (ms).
    public var delays: [String: Int]
    /// Sent once events are subscribed to.
    public var events: [Event]
    /// What `launcher.settings.get` answers at first; the fake core then
    /// keeps them, changed as asked. Nil: the settings methods fail.
    public var settings: Contract.LauncherSettingsState?
    /// What `launcher.menu` answers at first; pausing clipboard history
    /// changes it.
    public var menu: LauncherAnswers.Menu?

    public init(
        name: String, hello: JSONValue? = nil, refuseHello: Bool = false,
        searches: [String: LauncherAnswers.Search] = [:], chunks: [String: [Chunk]] = [:],
        searchDelays: [String: Int] = [:], shown: LauncherAnswers.Shown? = nil,
        actions: [String: LauncherAnswers.Actions] = [:],
        runs: [String: [JSONValue]] = [:], drags: [String: JSONValue] = [:], undo: [JSONValue] = [], views: [String: [JSONValue]] = [:],
        delays: [String: Int] = [:], events: [Event] = [],
        settings: Contract.LauncherSettingsState? = nil, menu: LauncherAnswers.Menu? = nil
    ) {
        self.name = name
        self.hello = hello
        self.refuseHello = refuseHello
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
    }

    public static func actionsKey(_ itemId: String, _ filter: String) -> String { "\(itemId)\t\(filter)" }

    private enum CodingKeys: String, CodingKey {
        case name, hello, refuseHello, searches, chunks, searchDelays, shown, actions, runs, drags, undo, views, delays, events
        case settings, menu
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try c.decode(String.self, forKey: .name),
            hello: try c.decodeIfPresent(JSONValue.self, forKey: .hello),
            refuseHello: try c.decodeIfPresent(Bool.self, forKey: .refuseHello) ?? false,
            searches: try c.decodeIfPresent([String: LauncherAnswers.Search].self, forKey: .searches) ?? [:],
            chunks: try c.decodeIfPresent([String: [Chunk]].self, forKey: .chunks) ?? [:],
            searchDelays: try c.decodeIfPresent([String: Int].self, forKey: .searchDelays) ?? [:],
            shown: try c.decodeIfPresent(LauncherAnswers.Shown.self, forKey: .shown),
            actions: try c.decodeIfPresent([String: LauncherAnswers.Actions].self, forKey: .actions) ?? [:],
            runs: try c.decodeIfPresent([String: [JSONValue]].self, forKey: .runs) ?? [:],
            drags: try c.decodeIfPresent([String: JSONValue].self, forKey: .drags) ?? [:],
            undo: try c.decodeIfPresent([JSONValue].self, forKey: .undo) ?? [],
            views: try c.decodeIfPresent([String: [JSONValue]].self, forKey: .views) ?? [:],
            delays: try c.decodeIfPresent([String: Int].self, forKey: .delays) ?? [:],
            events: try c.decodeIfPresent([Event].self, forKey: .events) ?? [],
            settings: try c.decodeIfPresent(Contract.LauncherSettingsState.self, forKey: .settings),
            menu: try c.decodeIfPresent(LauncherAnswers.Menu.self, forKey: .menu))
    }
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
    /// The settings as the launcher changed them.
    public private(set) var settings: Contract.LauncherSettingsState?
    /// The menu as pausing clipboard history changed it.
    public private(set) var menu: LauncherAnswers.Menu?

    public init(scenario: FakeScenario) {
        self.scenario = scenario
        settings = scenario.settings
        menu = scenario.menu
    }

    /// Changes the settings as something else would (⌘K's Set Hotkey, the
    /// other window), and says so to every connection.
    public func changeSettings(_ change: @Sendable (inout Contract.LauncherSettingsState) -> Void) {
        guard var now = settings else { return }
        change(&now)
        settings = now
        if let payload = try? JSONValue(encoding: now) { send(event: LauncherAnswers.settingsEvent, payload: payload) }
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
            var delay = scenario.delays[request.method] ?? 0
            if request.method == LauncherAnswers.searchMethod,
               let text = request.params?.objectValue?["text"]?.stringValue,
               let own = scenario.searchDelays[text] {
                delay = own
            }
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
        if cancelled.contains(request.id) { return }
        let outcome: Result<JSONValue, CoreError> = result(for: request)
        let response: WireResponse
        switch outcome {
        case .success(let value): response = WireResponse(id: request.id, result: value)
        case .failure(let error): response = WireResponse(id: request.id, error: error)
        }
        guard let bytes = try? WireCodec.encode(.response(response)) else { return }
        try? channel.send(bytes)
        if request.method == LauncherAnswers.searchMethod, case .success = outcome {
            sendChunks(for: request, on: channel)
        }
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

    /// A search's later parts, each after its pause, unless the search is
    /// cancelled meanwhile.
    private func sendChunks(for request: WireRequest, on channel: any ByteChannel) {
        let params = request.params?.objectValue ?? [:]
        let text = params["text"]?.stringValue ?? ""
        let seq = params["seq"]?.safeInteger ?? 0
        guard let chunks = scenario.chunks[text], !chunks.isEmpty else { return }
        let id = request.id
        Task {
            for (index, chunk) in chunks.enumerated() {
                if chunk.afterMs > 0 { try? await Task.sleep(for: .milliseconds(chunk.afterMs)) }
                guard await self.sendChunk(
                    chunk.search, seq: seq, part: index + 1, done: index == chunks.count - 1, request: id, on: channel) else { return }
            }
        }
    }

    private func sendChunk(
        _ search: LauncherAnswers.Search, seq: Int, part: Int, done: Bool, request id: Int,
        on channel: any ByteChannel
    ) -> Bool {
        if cancelled.contains(id) { return false }
        var search = search
        search.seq = seq
        search.part = part
        search.done = done
        guard let payload = try? JSONValue(encoding: search) else { return false }
        sendNotification(
            CoreNotice.eventMethod, ["name": .string(LauncherAnswers.resultsEvent), "payload": payload], on: channel)
        return true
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
            // Nothing typed finds what showing answers, unless said otherwise.
            var found = scenario.searches[text]
                ?? (text.isEmpty ? scenario.shown?.search : nil) ?? LauncherAnswers.Search()
            found.seq = params["seq"]?.safeInteger ?? 0
            found.part = 0
            if let chunks = scenario.chunks[text], !chunks.isEmpty { found.done = false }
            return encoded(found)
        case LauncherAnswers.shownMethod:
            var shown = scenario.shown ?? LauncherAnswers.Shown(search: scenario.searches[""] ?? LauncherAnswers.Search())
            shown.search.seq = 0
            shown.search.part = 0
            return encoded(shown)
        case LauncherAnswers.actionsMethod:
            let id = params["itemId"]?.stringValue ?? ""
            let filter = params["filter"]?.stringValue ?? ""
            return encoded(scenario.actions[FakeScenario.actionsKey(id, filter)] ?? LauncherAnswers.Actions())
        case LauncherAnswers.runMethod:
            let id = params["itemId"]?.stringValue ?? ""
            let action = params["action"]?.stringValue
                ?? (params["secondary"]?.boolValue == true ? "secondary" : nil)
            let key = action.map { "\(id) \($0)" }
            let context = params["context"]?.objectValue ?? [:]
            let continued = params["chosen"] != nil || context["selection"] != nil || params["token"] != nil
            let then = continued ? "\(key ?? id) then" : nil
            guard let use = [then, key, id].compactMap({ $0 }).first(where: { scenario.runs[$0] != nil }),
                  let answers = scenario.runs[use], !answers.isEmpty
            else { return .success(["kind": "done", "hide": true]) }
            let turn = runsUsed[use, default: 0]
            runsUsed[use] = turn + 1
            return .success(Self.filled(answers[min(turn, answers.count - 1)], from: params))
        case Contract.Methods.Undo.name:
            guard !scenario.undo.isEmpty else { return .success(.null) }
            let turn = runsUsed["\tundo", default: 0]
            runsUsed["\tundo"] = turn + 1
            return .success(scenario.undo[min(turn, scenario.undo.count - 1)])
        case Contract.Methods.ViewSearch.name, Contract.Methods.SubmitForm.name, Contract.Methods.ResolveForm.name:
            let viewId = params["viewId"]?.stringValue ?? ""
            let said = params["query"]?.stringValue ?? params["text"]?.stringValue
            let keys = [said.map { "\(request.method) \(viewId) \($0)" }, "\(request.method) \(viewId)", request.method]
            guard let use = keys.compactMap({ $0 }).first(where: { scenario.views[$0] != nil }),
                  let answers = scenario.views[use], !answers.isEmpty
            else {
                switch request.method {
                case Contract.Methods.ViewSearch.name: return .success([])
                case Contract.Methods.ResolveForm.name: return .success(.object([:]))
                default: return .success(["kind": "done", "hide": true])
                }
            }
            let turn = runsUsed["\t\(use)", default: 0]
            runsUsed["\t\(use)"] = turn + 1
            return .success(answers[min(turn, answers.count - 1)])
        case LauncherAnswers.menuMethod:
            return encoded(menu ?? LauncherAnswers.Menu())
        case LauncherAnswers.clipboardPauseMethod:
            let minutes = params["minutes"]?.safeInteger ?? 0
            if menu?.clipboard != nil {
                menu?.clipboard = LauncherAnswers.Menu.Clipboard(paused: minutes > 0, until: minutes > 0 ? "for \(minutes) min" : nil)
            }
            return encoded(menu ?? LauncherAnswers.Menu())
        case let method where method.hasPrefix("launcher.settings."):
            return settingsAnswer(method, params)
        case LauncherAnswers.dragMethod:
            let id = params["itemId"]?.stringValue ?? ""
            return .success(scenario.drags[id] ?? ["kind": "done", "hide": false])
        default:
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no \(request.method)."))
        }
    }

    /// The settings methods, on the settings this fake core keeps.
    private func settingsAnswer(_ method: String, _ params: JSONObject) -> Result<JSONValue, CoreError> {
        guard var now = settings else {
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no settings."))
        }
        now.rejected = nil
        let text = { (key: String) in params[key]?.stringValue ?? "" }
        switch method {
        case Contract.Methods.SettingsGet.name:
            break
        case Contract.Methods.SettingsSet.name:
            guard let patch = try? JSONValue.object(params).decode(Contract.LauncherSettingsPatch.self) else {
                return .failure(CoreError(code: ErrorCode.badParams, message: "Not a settings patch."))
            }
            Self.apply(patch, to: &now)
        case Contract.Methods.SettingsRemoveBinding.name:
            now.bindings.removeAll { $0.itemId == text("itemId") }
        case Contract.Methods.SettingsRemovePin.name:
            now.pins.removeAll { $0.id == text("id") }
        case Contract.Methods.SettingsRemoveExcludedApp.name:
            now.clipboardHistory.excludedApps.removeAll { $0.bundleId == text("bundleId") }
        case LauncherAnswers.addExcludedAppMethod:
            let path = text("path")
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            now.clipboardHistory.excludedApps.append(Contract.ExcludedApp(bundleId: "fake.\(name)", name: name))
        case LauncherAnswers.chooseScriptsFolderMethod:
            now.scriptsFolder = text("path")
        case Contract.Methods.SettingsOpenScriptsFolder.name:
            if now.scriptsFolder == nil { now.scriptsFolder = "~/Library/Application Support/Offlane/Scripts" }
        case Contract.Methods.SettingsTurnOffScripts.name:
            now.scriptsFolder = nil
            now.scripts.count = 0
        case Contract.Methods.SettingsResetDatabase.name:
            now.databaseProblem = nil
        case Contract.Methods.SettingsResetLearning.name, Contract.Methods.SettingsRequestPermission.name:
            return .success(.null)
        default:
            return .failure(CoreError(code: ErrorCode.noMethod, message: "The fake core has no \(method)."))
        }
        settings = now
        return encoded(now)
    }

    /// A patch's fields set on the settings, as the core sets them.
    static func apply(_ patch: Contract.LauncherSettingsPatch, to state: inout Contract.LauncherSettingsState) {
        if let value = patch.hotkey { state.hotkey = value }
        if let value = patch.returnOnFile { state.returnOnFile = value }
        if let value = patch.enabled { state.enabled = value }
        if let value = patch.useFinderSelection { state.useFinderSelection = value }
        if let value = patch.showInMenuBar { state.showInMenuBar = value }
        if let value = patch.showOn { state.showOn = value }
        if let value = patch.notifyRuns { state.notifyRuns = value }
        if let value = patch.saveResults { state.saveResults = value }
        if let value = patch.confirmSeconds { state.confirmSeconds = value }
        if let value = patch.justNow { state.justNow = value }
        if let value = patch.openAtLogin { state.openAtLogin = value ? .on : .off }
        if let value = patch.clipboardHistory?.enabled { state.clipboardHistory.enabled = value }
        if let value = patch.clipboardHistory?.retentionDays { state.clipboardHistory.retentionDays = value }
    }

    /// What came with a run put into its answer's strings.
    static func filled(_ answer: JSONValue, from params: JSONObject) -> JSONValue {
        let chosen = params["chosen"]?.objectValue
        let app = chosen?["app"]?.objectValue
        let selection = params["context"]?.objectValue?["selection"]?.stringValue ?? ""
        var query = CharacterSet.urlQueryAllowed
        query.remove(charactersIn: "&=+?#")
        let values = [
            "{chosen.app.path}": app?["path"]?.stringValue ?? "",
            "{chosen.app.name}": app?["name"]?.stringValue ?? "",
            "{chosen.folder}": chosen?["folder"]?.stringValue ?? "",
            "{selection:url}": selection.addingPercentEncoding(withAllowedCharacters: query) ?? "",
            "{selection}": selection,
        ]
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
        return fill(answer)
    }

    private func encoded(_ value: some Encodable) -> Result<JSONValue, CoreError> {
        do {
            return .success(try JSONValue(encoding: value))
        } catch {
            return .failure(CoreError(code: ErrorCode.failed, message: "The fake core couldn't write its answer."))
        }
    }
}
