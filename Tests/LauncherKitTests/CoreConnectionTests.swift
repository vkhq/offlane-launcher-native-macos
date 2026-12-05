import Foundation
import Testing

@testable import LauncherKit

/// Where a test's fake core is, if one is running: what the connection's
/// connect step finds, as a socket's path would.
private actor CoreSlot {
    var core: FakeCore?
    var connects = 0
    var starts = 0
    /// What a connect finds when no core is running.
    var squatter = false

    func put(_ core: FakeCore?) { self.core = core }
    func setSquatter(_ on: Bool) { squatter = on }
    func started() { starts += 1 }

    func connect() async throws -> any ByteChannel {
        connects += 1
        if squatter { throw CoreConnection.ConnectFailure.refused("not Offlane's code") }
        guard let core else { throw CoreConnection.ConnectFailure.nothingListening }
        return await core.connectInMemory()
    }
}

/// One channel for the first connect, then nothing listening.
private actor OneChannel {
    private var channel: (any ByteChannel)?
    var tries = 0
    init(_ channel: any ByteChannel) { self.channel = channel }
    func take() throws -> any ByteChannel {
        tries += 1
        guard let given = channel else { throw CoreConnection.ConnectFailure.nothingListening }
        channel = nil
        return given
    }
}

/// Waits until `condition` holds, or fails after `seconds`.
private func eventually(
    _ what: String, seconds: Double = 5, _ condition: @Sendable () async -> Bool
) async throws {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("timed out waiting for \(what)")
}

/// The updates a connection sent, collected as they come.
private actor Collected {
    var updates: [CoreConnection.Update] = []
    func add(_ update: CoreConnection.Update) { updates.append(update) }
    var statuses: [CoreConnection.Status] {
        updates.compactMap { if case .status(let s) = $0 { return s } else { return nil } }
    }
    var refetches: [CoreConnection.Refetch] {
        updates.compactMap { if case .refetch(let r) = $0 { return r } else { return nil } }
    }
    var events: [String] {
        updates.compactMap { if case .event(let topic, _) = $0 { return topic } else { return nil } }
    }
}

private func watch(_ connection: CoreConnection) -> Collected {
    let collected = Collected()
    Task {
        for await update in connection.updates { await collected.add(update) }
    }
    return collected
}

private let quick = CoreConnection.Options(
    helloTimeout: .milliseconds(300), backoff: Backoff(first: .milliseconds(10), limit: .milliseconds(40)))

private let saf = SearchAnswer(
    sections: [ResultSection(heading: "Applications", items: [Item(id: "app:/Applications/Safari.app", source: "app", title: "Safari")])])

struct CoreSessionTests {
    @Test func callsAreAnsweredByTheirIds() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf]))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
        async let a = session.search("saf", seq: 7)
        async let b = session.search("nothing", seq: 8)
        let (found, none) = try await (a, b)
        #expect(found.seq == 7 && found.sections == saf.sections)
        #expect(none.seq == 8 && none.sections.isEmpty)
    }

    /// Requests sent without waiting reach the core in the order sent;
    /// each answer is kept until asked for, however late it is asked.
    @Test func sentCallsGoInOrderAndKeepTheirAnswers() async throws {
        let core = FakeCore(scenario: FakeScenario(
            name: "t", searches: ["saf": saf], delays: [Contract.Methods.Shown.name: 200]))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
        let shown = try await session.send(Contract.Methods.Shown.self, Contract.Nothing())
        let state = try await session.send(Contract.Methods.State.self, Contract.Nothing())
        let found = try await session.send(
            Contract.Methods.NativeSearch.self, Contract.NativeSearchParams(text: "saf", seq: 3))
        let started = Date()
        // The search is answered without waiting for the slow `shown`.
        #expect(SearchAnswer(try await found()).sections == saf.sections)
        #expect(Date().timeIntervalSince(started) < 0.15)
        // Answered meanwhile, and kept.
        try await Task.sleep(for: .milliseconds(250))
        _ = try await state()
        _ = try await shown()
        let order = await core.methods.filter { $0 != CoreHello.method }
        #expect(order == [Contract.Methods.Shown.name, Contract.Methods.State.name, Contract.Methods.NativeSearch.name])
        // Sent before the connection ended, asked for after: it fails.
        let late = try await session.send(Contract.Methods.Shown.self, Contract.Nothing())
        await core.dropAll()
        #expect(await session.untilEnded() == .lost)
        await #expect(throws: CoreCallError.lost) { try await late() }
        await #expect(throws: CoreCallError.lost) { try await session.send("launcher.state", nil) }
    }

    @Test func coreErrorsComeBackAsTheyCame() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t"))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
        await #expect(throws: CoreCallError.self) { try await session.call("launcher.nothing", nil) }
        do {
            _ = try await session.call("launcher.nothing", nil)
        } catch CoreCallError.core(let error) {
            #expect(error.code == ErrorCode.noMethod)
        }
    }

    @Test func aCancelledCallFailsAtOnceAndTheCoreIsTold() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf], delays: [Contract.Methods.NativeSearch.name: 400]))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
        let call = Task { try await session.search("saf", seq: 1) }
        try await eventually("the search to reach the core") { await core.methods.contains(Contract.Methods.NativeSearch.name) }
        let started = Date()
        call.cancel()
        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(Date().timeIntervalSince(started) < 0.3)
        try await eventually("cancel to reach the core") { await core.methods.contains("cancel") }
        let cancel = await core.received.last
        #expect(cancel == .notification(WireNotification(method: "cancel", params: ["id": 2])))
        // The core sends no answer for it, and the session still works.
        let next = try await session.search("saf", seq: 2)
        #expect(next.seq == 2)
    }

    @Test func callsInFlightFailWhenTheConnectionEnds() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", delays: [Contract.Methods.NativeSearch.name: 5_000]))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
        let call = Task { try await session.search("saf", seq: 1) }
        try await eventually("the search to reach the core") { await core.methods.contains(Contract.Methods.NativeSearch.name) }
        await core.dropAll()
        await #expect(throws: CoreCallError.lost) { try await call.value }
        #expect(await session.untilEnded() == .lost)
        await #expect(throws: CoreCallError.lost) { try await session.call("hello", nil) }
    }

    @Test func aBrokenFrameEndsTheConnection() async throws {
        let (client, server) = MemoryChannel.pair()
        let session = CoreSession(channel: client)
        await session.start()
        let call = Task { try await session.call("hello", nil) }
        try server.send([0x00, 0x00, 0x00, 0x02, 0x07, 0x7B, 0x7D])
        await #expect(throws: CoreCallError.self) { try await call.value }
        if case .wire(let error) = await session.untilEnded() {
            #expect(error.fault == .badKind)
        } else {
            Issue.record("expected a wire fault")
        }
        #expect(server.isClosed)
    }

    @Test func binaryAnswersCarryTheirBytes() async throws {
        let (client, server) = MemoryChannel.pair()
        let session = CoreSession(channel: client)
        await session.start()
        let call = Task { try await session.call("page.picture", nil) }
        var reader = MessageReader(side: .core)
        var id = 0
        for try await chunk in server.incoming {
            if case .request(let r) = try reader.push(chunk).first { id = r.id; break }
        }
        try server.send(WireCodec.encode(.response(WireResponse(id: id, result: ["binary": true, "w": 2]))))
        try server.send(WireCodec.encodeBinary([1, 2, 3]))
        let answer = try await call.value
        #expect(answer.result == ["binary": true, "w": 2])
        #expect(answer.binary == [1, 2, 3])
    }

    @Test func notificationsAreReadAsTheCoresNotices() {
        #expect(CoreNotice(WireNotification(method: "event", params: ["topic": "launcher:results", "data": [1]]))
            == .event(topic: "launcher:results", data: [1]))
        #expect(CoreNotice(WireNotification(method: "event", params: ["topic": "lagged", "data": ["dropped": 3]])) == .lagged)
        #expect(CoreNotice(WireNotification(method: "challenge", params: ["nonce": "ab", "connection": "c1"]))
            == .challenge(Contract.Challenge(nonce: "ab", connection: "c1")))
        let odd = WireNotification(method: "launcher.somethingNew", params: nil)
        #expect(CoreNotice(odd) == .unknown(odd))
        #expect(CoreNotice(WireNotification(method: "event", params: ["data": 1])) == .unknown(WireNotification(method: "event", params: ["data": 1])))
    }
}

struct CoreConnectionTests {
    @Test func backoffDoublesToItsLimitAndStartsAgain() {
        var backoff = Backoff()
        let waits = (0..<7).map { _ in backoff.wait() }
        #expect(waits == [.milliseconds(100), .milliseconds(200), .milliseconds(400), .milliseconds(800), .milliseconds(1600), .seconds(2), .seconds(2)])
        backoff.reset()
        #expect(backoff.wait() == .milliseconds(100))
    }

    @Test func helloIsTheLaunchersOwn() {
        #expect(CoreHello(version: "1.2.3").params
            == ["protocol": [1, 1], "client": "launcher", "version": "1.2.3", "build": "packaged"])
        #expect(CoreHello(version: "1", developmentSecret: "s3").params
            == ["protocol": [1, 1], "client": "launcher", "version": "1", "build": "development", "dev": "s3"])
        let hello = SchemaCheck.core.root["connection"]?.objectValue?["hello"]?.objectValue?["params"]
        #expect(SchemaCheck.core.validate(hello, CoreHello(version: "1").params).isEmpty)
    }

    @Test func helloThenSubscribeThenCalls() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf]))
        let slot = CoreSlot()
        await slot.put(core)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(version: "9"), options: quick)
        let seen = watch(connection)
        await connection.start()
        let found = try await connection.search("saf", seq: 3)
        #expect(found.sections == saf.sections)
        #expect(await connection.status == .connected)
        let received = await core.received
        #expect(received.first == .request(WireRequest(id: 1, method: "hello", params: CoreHello(version: "9").params)))
        #expect(received.dropFirst().first == .request(WireRequest(
            id: 2, method: "subscribe", params: ["topics": .array(Contract.Topic.names.map { .string($0) })])))
        #expect(received.dropFirst(2).first == .request(WireRequest(id: 3, method: "launcher.attach", params: nil)))
        #expect(await connection.welcome?.core == Contract.coreVersion)
        #expect(await core.hasScreen)
        #expect(await core.problems == [])
        try await eventually("connected") { await seen.statuses == [.connected] }
        await connection.stop()
    }

    /// A packaged launcher waits for the challenge, reads its secret and
    /// answers it; a core holding the same secret lets it in.
    @Test func aPackagedLauncherAnswersTheChallenge() async throws {
        let secret = [UInt8](repeating: 0x5a, count: 32)
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf], launcherSecret: secret))
        let slot = CoreSlot()
        await slot.put(core)
        let keychain = FakeLauncherSecret(.success(secret))
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(version: "9", launcherSecret: keychain), options: quick)
        await connection.start()
        let found = try await connection.search("saf", seq: 1)
        #expect(found.sections == saf.sections)
        #expect(await connection.status == .connected)
        let challenge = try #require(await connection.challenge)
        let received = await core.received
        let proof = try LauncherProof.proof(secret: secret, challenge: challenge)
        #expect(received.first == .request(WireRequest(id: 1, method: "hello", params: [
            "protocol": [1, 1], "client": "launcher", "version": "9", "build": "packaged", "proof": .string(proof),
        ])))
        #expect(keychain.reads == 1)
        #expect(await core.problems == [])
        await connection.stop()
    }

    /// The wrong secret is refused by the core; once the keychain holds the
    /// one the core has (erasing Offlane's data makes a new one), the next
    /// try reads it again and gets in.
    @Test func aRefusedProofIsReadAgainAndTriedAgain() async throws {
        let secret = [UInt8](repeating: 0x5a, count: 32)
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf], launcherSecret: secret))
        let slot = CoreSlot()
        await slot.put(core)
        let keychain = FakeLauncherSecret(.success([UInt8](repeating: 0x11, count: 32)))
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(launcherSecret: keychain), options: quick)
        let seen = watch(connection)
        await connection.start()
        try await eventually("refused") { await connection.status == .refused("The core didn't accept this launcher: This client couldn't prove it is Offlane.") }
        #expect(AwayNotice.forStatus(await connection.status)?.kind == .refused)
        keychain.set(.success(secret))
        try await eventually("connected") { await connection.status == .connected }
        #expect(keychain.reads >= 2)
        try await eventually("seen connected") { await seen.statuses.last == .connected }
        await connection.stop()
    }

    /// A secret that can't be read without asking the person (or isn't
    /// there) sends no `hello` at all: the panel says it can't connect, and
    /// it is tried again.
    @Test func aSecretThatCantBeReadIsShownAsCantConnect() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", launcherSecret: [UInt8](repeating: 1, count: 32)))
        let slot = CoreSlot()
        await slot.put(core)
        let keychain = FakeLauncherSecret(.failure(.notAllowed))
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(launcherSecret: keychain), options: quick)
        await connection.start()
        try await eventually("refused") { await connection.status == .refused(LauncherSecretError.notAllowed.reason) }
        #expect(AwayNotice.forStatus(await connection.status)?.kind == .refused)
        try await eventually("tried again") { keychain.reads >= 2 }
        #expect(await core.received.isEmpty)
        await #expect(throws: CoreCallError.notConnected) { try await connection.search("saf", seq: 1) }
        keychain.set(.failure(.missing))
        try await eventually("missing") { await connection.status == .refused(LauncherSecretError.missing.reason) }
        await connection.stop()
    }

    /// A core that never sends its challenge: the packaged launcher gives up
    /// within hello's time and tries again, as for an unanswered hello.
    @Test func noChallengeNoHello() async throws {
        let (client, server) = MemoryChannel.pair()
        let slot = OneChannel(client)
        let keychain = FakeLauncherSecret(.success([UInt8](repeating: 1, count: 32)))
        let connection = CoreConnection(connect: { try await slot.take() }, hello: CoreHello(launcherSecret: keychain), options: quick)
        await connection.start()
        try await eventually("a second try") { await slot.tries >= 2 }
        #expect(keychain.reads == 0)
        #expect(await connection.status == .reconnecting)
        _ = server
        await connection.stop()
    }

    @Test func withNoConnectionCallsFailAtOnce() async throws {
        let slot = CoreSlot()
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        await connection.start()
        try await eventually("a try") { await slot.connects > 0 }
        await #expect(throws: CoreCallError.notConnected) { try await connection.search("saf", seq: 1) }
        await connection.stop()
    }

    /// The core goes away mid-call and comes back: the call fails, the rows
    /// are to be dimmed, then fetched again once it is back.
    @Test func killAndRestart() async throws {
        let first = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf], delays: [Contract.Methods.NativeSearch.name: 5_000]))
        let slot = CoreSlot()
        await slot.put(first)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        let seen = watch(connection)
        await connection.start()
        try await eventually("connected") { await connection.status == .connected }
        let call = Task { try await connection.search("saf", seq: 1) }
        try await eventually("the search to reach the core") { await first.methods.contains(Contract.Methods.NativeSearch.name) }

        await slot.put(nil)
        await first.dropAll()
        await #expect(throws: CoreCallError.lost) { try await call.value }
        try await eventually("reconnecting") { await connection.status == .reconnecting }
        await #expect(throws: CoreCallError.notConnected) { try await connection.search("saf", seq: 2) }
        let tries = await slot.connects
        try await eventually("more tries") { await slot.connects >= tries + 2 }

        let second = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf]))
        await slot.put(second)
        try await eventually("connected again") { await connection.status == .connected }
        let found = try await connection.search("saf", seq: 3)
        #expect(found.seq == 3)
        #expect(await second.methods.prefix(2) == ["hello", "subscribe"])
        try await eventually("a refetch") { await seen.refetches == [.reconnected] }
        #expect(await seen.statuses == [.connected, .reconnecting, .connected])
        await connection.stop()
    }

    /// A call made while `hello` is under way waits for it; a `hello` never
    /// answered is given up on, and tried again.
    @Test func lateHello() async throws {
        let late = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": saf], delays: ["hello": 150]))
        let slot = CoreSlot()
        await slot.put(late)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        await connection.start()
        try await eventually("hello sent") { await late.methods.contains("hello") }
        #expect(await connection.status == .connecting)
        let found = try await connection.search("saf", seq: 1)
        #expect(found.sections == saf.sections)
        #expect(await late.methods == ["hello", "subscribe", "launcher.attach", Contract.Methods.NativeSearch.name])
        await connection.stop()

        let silent = FakeCore(scenario: FakeScenario(name: "t", delays: ["hello": 60_000]))
        let slot2 = CoreSlot()
        await slot2.put(silent)
        let waiting = CoreConnection(connect: { try await slot2.connect() }, hello: CoreHello(), options: quick)
        await waiting.start()
        try await eventually("hello sent") { await silent.methods.contains("hello") }
        await #expect(throws: CoreCallError.notConnected) { try await waiting.search("saf", seq: 1) }
        try await eventually("a second try") { await slot2.connects >= 2 }
        #expect(await waiting.status == .reconnecting)
        // The hello given up on was cancelled, so the core can let it go.
        #expect(await silent.methods.contains("cancel"))
        await waiting.stop()
    }

    @Test func aCoreThatRefusesTheLauncher() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", refuseHello: true))
        let slot = CoreSlot()
        await slot.put(core)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        await connection.start()
        try await eventually("refused") {
            if case .refused = await connection.status { return true } else { return false }
        }
        #expect(await core.methods.allSatisfy { $0 == "hello" })
        await connection.stop()
    }

    /// Something that isn't the core at the socket: refused, nothing sent,
    /// and tried again; once the core is there, connected.
    @Test func aSquatterIsRefused() async throws {
        let slot = CoreSlot()
        await slot.setSquatter(true)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        await connection.start()
        try await eventually("refused") { await connection.status == .refused("not Offlane's code") }
        try await eventually("tried again") { await slot.connects >= 3 }
        #expect(await slot.starts == 0)
        let core = FakeCore(scenario: FakeScenario(name: "t"))
        await slot.put(core)
        await slot.setSquatter(false)
        try await eventually("connected") { await connection.status == .connected }
        await connection.stop()
    }

    /// Nothing answers: the core is started, once, and connected to.
    @Test func theCoreIsStartedWhenNothingAnswers() async throws {
        let slot = CoreSlot()
        let connection = CoreConnection(
            connect: { try await slot.connect() }, hello: CoreHello(),
            startCore: {
                await slot.started()
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    await slot.put(FakeCore(scenario: FakeScenario(name: "t")))
                }
            }, options: quick)
        await connection.start()
        try await eventually("connected") { await connection.status == .connected }
        #expect(await slot.starts == 1)
        #expect(await slot.connects >= 2)
        await connection.stop()
    }

    @Test func eventsAndLagged() async throws {
        let core = FakeCore(scenario: FakeScenario(
            name: "t", events: [
                .init(topic: "launcher:held", data: .null), .init(topic: "lagged", data: ["dropped": 2], afterMs: 20),
            ]))
        let slot = CoreSlot()
        await slot.put(core)
        let connection = CoreConnection(connect: { try await slot.connect() }, hello: CoreHello(), options: quick)
        let seen = watch(connection)
        await connection.start()
        try await eventually("the event") { await seen.events == ["launcher:held"] }
        try await eventually("lagged") { await seen.refetches == [.lagged] }
        await core.send(topic: "launcher:finished", data: [])
        try await eventually("a later event") { await seen.events == ["launcher:held", "launcher:finished"] }
        #expect(await core.problems == [])
        await connection.stop()
        #expect(await connection.status == .stopped)
    }
}

struct FakeCoreTests {
    private func greeted(_ core: FakeCore) async throws -> CoreSession {
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "test").params)
        return session
    }

    @Test func runAnswersAreUsedInTurn() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", runs: [
            "a open": [["kind": "done", "hide": false, "toast": "one"], ["kind": "done", "hide": false, "toast": "two"]],
        ]))
        let session = try await greeted(core)
        var toasts: [String?] = []
        for _ in 0..<3 {
            if case .done(let done) = try await session.run("a", action: "open").value { toasts.append(done.toast) }
        }
        #expect(toasts == ["one", "two", "two"])
        if case .done(let done) = try await session.run("b", action: "open").value {
            #expect(done.hide)
        } else {
            Issue.record("not done")
        }
        #expect(await core.problems == [])
    }

    /// Like the core: the challenge first, nothing before `hello`, a topic
    /// not the launcher's refused, and events only on what is followed.
    @Test func itGreetsAsTheCoreDoes() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t"))
        let session = CoreSession(channel: await core.connectInMemory())
        let notices = session.notifications
        await session.start()
        var iterator = notices.makeAsyncIterator()
        guard case .challenge(let challenge)? = (await iterator.next()).map(CoreNotice.init) else {
            Issue.record("no challenge")
            return
        }
        #expect(challenge.nonce.count == 64)
        await #expect(throws: CoreCallError.self) { _ = try await session.call(Contract.Methods.Undo.self, Contract.Nothing()) }
        let welcome = try await session.call(CoreHello.method, CoreHello(version: "t").params).result
            .decode(Contract.Welcome.self)
        #expect(welcome.connection == challenge.connection)
        await #expect(throws: CoreCallError.self) {
            _ = try await session.call("subscribe", ["topics": ["tools:job-updated"]])
        }
        await core.send(topic: "launcher:finished", data: [])
        _ = try await session.call("subscribe", ["topics": ["launcher:held"]])
        await core.send(topic: "launcher:held", data: .null)
        guard case .event(let topic, _)? = (await iterator.next()).map(CoreNotice.init) else {
            Issue.record("no event")
            return
        }
        #expect(topic == "launcher:held")
        #expect(await core.problems == [])
    }

    /// What doesn't fit the schema is found, either way.
    @Test func whatDoesNotFitIsFound() async throws {
        let core = FakeCore(scenario: FakeScenario(name: "t", runs: ["a": [["kind": "done"]]]))
        let session = try await greeted(core)
        _ = try? await session.call("launcher.run", ["itemId": "a"])
        let problems = await core.problems
        #expect(problems.contains { $0.hasPrefix("launcher: launcher.run") && $0.contains("needs action") })
        #expect(problems.contains { $0.hasPrefix("core: launcher.run.value") })
    }

    @Test func coreIdentityIsInTheCoresForm() {
        #expect(CoreIdentity.requirement
            == #"anchor apple generic and certificate leaf[subject.OU] = "JXN3BBVV75" and identifier "app.offlane.desktop""#)
        #expect(CoreIdentity.fits(team: CoreIdentity.team, identifier: CoreIdentity.identifier))
        #expect(!CoreIdentity.fits(team: "jxn3bbvv75", identifier: "app.offlane.desktop"))
        #expect(!CoreIdentity.fits(team: "JXN3BBVV75", identifier: #"app" or anchor apple"#))
        #expect(!CoreIdentity.fits(team: "JXN3BBVV75", identifier: "app..offlane"))
        #expect(CoreIdentity.fits(team: "JXN3BBVV75", identifier: "offlane"))
    }

    @Test func theContainingApp() {
        #expect(ContainingApp.offlaneApp(launcherBundle: "/Applications/Offlane.app/Contents/Library/LoginItems/Offlane Launcher.app")
            == "/Applications/Offlane.app")
        #expect(ContainingApp.offlaneApp(launcherBundle: "/Applications/Offlane.app/Contents/Library/LoginItems/Offlane Launcher.app/")
            == "/Applications/Offlane.app")
        #expect(ContainingApp.offlaneApp(launcherBundle: "/Users/a/Downloads/Offlane Launcher.app") == nil)
        #expect(ContainingApp.offlaneApp(launcherBundle: "/x/Contents/Library/LoginItems/Offlane Launcher.app") == nil)
        #expect(ContainingApp.coreExecutable(offlaneApp: "/Applications/Offlane.app") == "/Applications/Offlane.app/Contents/MacOS/Offlane")
    }
}

/// Every recorded reference state plays back through the fake core into
/// exactly what the reference showed.
struct RecordedStateTests {
    static func recorded() throws -> [(String, ResultsShown)] {
        let folder = Repo.root.appendingPathComponent("reference/shots")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".json") && $0.first?.isNumber == true }.sorted()
        return try names.compactMap { file in
            let shot = try RecordedShot.load(folder.appendingPathComponent(file))
            return shot.shown.map { (shot.name, $0) }
        }
    }

    @Test func everyStatePlaysBackThroughTheFakeCore() async throws {
        let states = try Self.recorded()
        #expect(states.count >= 25)
        for (name, shown) in states {
            let away = shown.footer?.said == CoreAway.note
            let core = FakeCore(scenario: FakeScenario(recorded: shown, name: name, away: away))
            let session = CoreSession(channel: await core.connectInMemory())
            await session.start()
            _ = try await session.call(CoreHello.method, CoreHello(version: "t").params)
            var played = try await RecordedState.replay(shown, through: session, away: away)
            if away { played = played.whileAway() }
            #expect(played == shown, "\(name)")
            #expect(await core.problems == [], "\(name)")

            await session.close()
        }
    }

    @Test func awayDimsEveryRowAndSaysSo() {
        let shown = ResultsShown(
            query: "saf",
            sections: [ResultSection(heading: "A", items: [
                Item(id: "a", source: "app", title: "A"), Item(id: "b", source: "app", title: "B", dimmed: "No"),
            ])],
            footer: FooterShown(said: "Done", entries: [.init(label: "Open", keys: ["↵"])]))
        let away = shown.whileAway()
        #expect(away.rows.map(\.dimmed) == [CoreAway.dimmed, "No"])
        #expect(away.footer == FooterShown(said: CoreAway.note, entries: [.init(label: "Open", keys: ["↵"])]))
        #expect(ResultsShown().whileAway().footer?.said == CoreAway.note)
    }
}
