import Foundation

/// How long to wait before each try at reaching the core again: 100 ms,
/// doubling, at most 2 s; back to the start once connected.
public struct Backoff: Sendable, Equatable {
    public let first: Duration
    public let limit: Duration
    private var next: Duration

    public init(first: Duration = .milliseconds(100), limit: Duration = .seconds(2)) {
        self.first = first
        self.limit = limit
        next = first
    }

    public mutating func wait() -> Duration {
        let now = next
        next = min(next * 2, limit)
        return now
    }

    public mutating func reset() { next = first }
}

/// What the core sends unasked: the challenge it opens a connection with,
/// an event on a topic (`event { topic, data }`), or word that this
/// connection fell behind and missed some (the `lagged` topic), so what is
/// shown must be fetched again.
public enum CoreNotice: Sendable, Equatable {
    case challenge(Contract.Connection.Challenge)
    case event(topic: String, data: JSONValue)
    case lagged
    /// A notification this launcher doesn't know, left alone.
    case unknown(WireNotification)

    public static let laggedTopic = "lagged"

    public init(_ notification: WireNotification) {
        switch notification.method {
        case Contract.Connection.challengeMethod:
            if let challenge = try? (notification.params ?? .null).decode(Contract.Connection.Challenge.self) {
                self = .challenge(challenge)
                return
            }
        case Contract.Connection.eventMethod:
            if let params = notification.params?.objectValue, let topic = params["topic"]?.stringValue {
                self = topic == Self.laggedTopic ? .lagged : .event(topic: topic, data: params["data"] ?? .null)
                return
            }
        default:
            break
        }
        self = .unknown(notification)
    }
}

/// The launcher's connection to the core, kept up for as long as the
/// launcher runs: finds the socket, checks who serves it, says `hello`,
/// subscribes to events, and when the connection ends tries again after a
/// growing pause, starting the core if nothing answers. While it is away the
/// status says so (the panel dims its rows); once back, everything shown is
/// fetched again.
public actor CoreConnection: CoreCaller {
    public enum Status: Sendable, Equatable {
        /// Before the first connection: nothing to dim yet.
        case connecting
        case connected
        /// The core was reached before, or the first try failed: trying again.
        case reconnecting
        /// What serves the socket isn't the core, or the core didn't accept
        /// this launcher. Tried again all the same, as a real core may come.
        case refused(String)
        case stopped

        /// Whether calls can be made now.
        public var isConnected: Bool { self == .connected }
    }

    /// Why what is shown must be fetched again.
    public enum Refetch: Sendable, Equatable {
        case reconnected
        case lagged
    }

    public enum Update: Sendable, Equatable {
        case status(Status)
        case event(topic: String, data: JSONValue)
        case refetch(Refetch)
    }

    /// Why a try at connecting didn't give a channel to the core.
    public enum ConnectFailure: Error, Equatable, Sendable {
        /// Nothing listens at the socket's path: the core isn't running.
        case nothingListening
        /// Something listens there, but it isn't the core.
        case refused(String)
        case failed(String)
    }

    public struct Options: Sendable {
        public var helloTimeout: Duration
        public var backoff: Backoff
        /// The topics to follow after `hello` (none: no `subscribe`).
        public var topics: [String]
        /// Whether this connection is the launcher's screen
        /// (`launcher.attach`): the core then asks it to hold hotkeys, show
        /// dialogs and carry out effects (`launcher:screen`).
        public var attach: Bool

        public init(
            helloTimeout: Duration = .seconds(2), backoff: Backoff = Backoff(), topics: [String] = Contract.Topic.names,
            attach: Bool = true
        ) {
            self.helloTimeout = helloTimeout
            self.backoff = backoff
            self.topics = topics
            self.attach = attach
        }
    }

    public typealias Connect = @Sendable () async throws -> any ByteChannel
    public typealias StartCore = @Sendable () async -> Void

    public static let subscribeMethod = Contract.Connection.subscribeMethod

    private let connect: Connect
    private let hello: CoreHello
    private let startCore: StartCore?
    private let options: Options
    private var current: CoreSession?
    private var handshaking = false
    private var handshakeWaiters: [CheckedContinuation<CoreSession?, Never>] = []
    private var running: Task<Void, Never>?
    private var stopped = false
    public private(set) var status: Status = .connecting
    /// What the core answered to `hello` on the current connection.
    public private(set) var welcome: Contract.Connection.Welcome?
    /// The challenge the core opened the current connection with.
    public private(set) var challenge: Contract.Connection.Challenge?
    private let updateSink: AsyncStream<Update>.Continuation

    /// Status changes, events and refetches, in order.
    public nonisolated let updates: AsyncStream<Update>

    public init(connect: @escaping Connect, hello: CoreHello, startCore: StartCore? = nil, options: Options = Options()) {
        self.connect = connect
        self.hello = hello
        self.startCore = startCore
        self.options = options
        var sink: AsyncStream<Update>.Continuation!
        updates = AsyncStream(bufferingPolicy: .unbounded) { sink = $0 }
        updateSink = sink
    }

    public func start() {
        guard running == nil, !stopped else { return }
        running = Task { await self.run() }
    }

    /// Closes the connection and stops trying.
    public func stop() async {
        stopped = true
        running?.cancel()
        await current?.close()
        current = nil
        endHandshake(nil)
        set(.stopped)
        updateSink.finish()
    }

    /// Calls the core on the current connection. While a try at connecting
    /// is under way (finding the socket, its check, `hello`) the call waits
    /// for it; with no connection it fails at once with
    /// `.notConnected`, and a connection that ends under it fails it with
    /// `.lost`.
    public func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer {
        try await session().call(method, params)
    }

    public func notify(_ method: String, _ params: JSONValue?) async throws {
        try await session().notify(method, params)
    }

    /// Sent on the current connection (see `CoreCaller.send`): requests
    /// sent one after another go on the same connection in that order,
    /// unless it ends between them, when the later ones fail.
    public func send(_ method: String, _ params: JSONValue?) async throws -> SentCall {
        try await session().send(method, params)
    }

    /// All on the current connection, written together in order.
    public func sendAll(_ requests: [CoreRequest]) async throws -> [SentCall] {
        try await session().sendAll(requests)
    }

    private func session() async throws -> CoreSession {
        if let current { return current }
        if handshaking, let session = await withCheckedContinuation({ handshakeWaiters.append($0) }) {
            return session
        }
        throw CoreCallError.notConnected
    }

    private func set(_ new: Status) {
        guard new != status, status != .stopped else { return }
        status = new
        updateSink.yield(.status(new))
    }

    private func endHandshake(_ session: CoreSession?) {
        handshaking = false
        let waiters = handshakeWaiters
        handshakeWaiters = []
        for waiter in waiters { waiter.resume(returning: session) }
    }

    private func run() async {
        var backoff = options.backoff
        var startedCore = false
        var everConnected = false
        while !stopped && !Task.isCancelled {
            var refused = false
            // Calls made from here until the try ends wait for it.
            handshaking = true
            do {
                let channel: any ByteChannel
                do {
                    channel = try await connect()
                } catch {
                    endHandshake(nil)
                    throw error
                }
                let session = CoreSession(channel: channel)
                await session.start()
                let notices = NoticeReader(session.notifications)
                do {
                    welcome = try await greet(session, notices)
                } catch {
                    await session.close()
                    endHandshake(nil)
                    throw error
                }
                guard !stopped else {
                    await session.close()
                    endHandshake(nil)
                    return
                }
                current = session
                endHandshake(session)
                backoff.reset()
                startedCore = false
                set(.connected)
                if everConnected { updateSink.yield(.refetch(.reconnected)) }
                everConnected = true
                while let notification = await notices.next() {
                    switch CoreNotice(notification) {
                    case .challenge(let said): challenge = said
                    case .event(let topic, let data): updateSink.yield(.event(topic: topic, data: data))
                    case .lagged: updateSink.yield(.refetch(.lagged))
                    case .unknown(let n): ContractLog.unknown("notification", "method", n.method)
                    }
                }
                current = nil
                welcome = nil
                challenge = nil
            } catch ConnectFailure.nothingListening {
                if !startedCore, let startCore {
                    startedCore = true
                    await startCore()
                }
            } catch ConnectFailure.refused(let why) {
                refused = true
                set(.refused(why))
            } catch let failure as LauncherSecretError {
                refused = true
                if status != .refused(failure.reason) { ContractLog.note(failure.reason) }
                set(.refused(failure.reason))
            } catch CoreCallError.core(let error) where error.code == ErrorCode.unauthenticated {
                refused = true
                set(.refused("The core didn't accept this launcher: \(error.message)"))
            } catch {
                // Tried again below.
            }
            guard !stopped && !Task.isCancelled else { return }
            if !refused { set(.reconnecting) }
            do {
                try await Task.sleep(for: backoff.wait())
            } catch {
                return
            }
        }
    }

    /// `hello` within its time, then `subscribe` to the topics, then
    /// `launcher.attach` (a core that doesn't know either is fine). A
    /// packaged launcher first waits for the core's challenge, within the
    /// same time, and answers it with its own secret, read now: a secret it
    /// can't read is a refusal, tried again later like any other.
    private func greet(_ session: CoreSession, _ notices: NoticeReader) async throws -> Contract.Connection.Welcome? {
        let timeout = options.helloTimeout
        let params: JSONValue
        if hello.answersChallenge {
            let said = try await withThrowingTaskGroup(of: Contract.Connection.Challenge?.self) { group in
                group.addTask { await notices.challenge() }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    return nil
                }
                defer { group.cancelAll() }
                guard let first = try await group.next(), let said = first else { throw CoreCallError.timedOut }
                return said
            }
            challenge = said
            params = try hello.params(answering: said)
        } else {
            params = hello.params
        }
        let answer = try await withThrowingTaskGroup(of: CoreAnswer?.self) { group in
            group.addTask { try await session.call(CoreHello.method, params) }
            group.addTask {
                try await Task.sleep(for: timeout)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let answer = first else { throw CoreCallError.timedOut }
            return answer
        }
        if !options.topics.isEmpty {
            do {
                let topics = Contract.Connection.Topics(topics: options.topics)
                _ = try await session.call(Self.subscribeMethod, try JSONValue(encoding: topics))
            } catch CoreCallError.core(let error) where error.code == ErrorCode.noMethod || error.code == ErrorCode.badParams {
                ContractLog.note("the core didn't take subscribe (\(error.message)); events come unasked or not at all")
            }
        }
        if options.attach {
            do {
                _ = try await session.call(Contract.Methods.Attach.name, nil)
                ContractLog.note("this launcher is Offlane's screen")
            } catch CoreCallError.core(let error) where error.code != ErrorCode.unauthenticated {
                ContractLog.note("the core didn't take this launcher as its screen: \(error.message)")
            }
        }
        let welcome = try? answer.result.decode(Contract.Connection.Welcome.self)
        if welcome == nil { ContractLog.note("the core's welcome didn't fit the schema") }
        return welcome
    }
}

/// The one reader of a session's notifications: `hello` may read the
/// challenge before the connection's loop reads the rest. Anything else that
/// comes before the challenge is kept and handed on first. One reader at a
/// time, one after the other (the handshake's, then the loop's), so it holds
/// no lock.
final class NoticeReader: @unchecked Sendable {
    private var iterator: AsyncStream<WireNotification>.AsyncIterator
    private var early: [WireNotification] = []

    init(_ stream: AsyncStream<WireNotification>) {
        iterator = stream.makeAsyncIterator()
    }

    /// The next notification; nil once the connection has ended. Only one
    /// caller reads at a time (the handshake, then the loop).
    func next() async -> WireNotification? {
        if !early.isEmpty { return early.removeFirst() }
        var reading = iterator
        let next = await reading.next()
        iterator = reading
        return next
    }

    /// The core's challenge, keeping what came before it; nil if the
    /// connection ends first.
    func challenge() async -> Contract.Connection.Challenge? {
        while true {
            var reading = iterator
            guard let notification = await reading.next() else { return nil }
            iterator = reading
            if case .challenge(let said) = CoreNotice(notification) { return said }
            early.append(notification)
        }
    }
}
