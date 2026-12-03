import Foundation

/// Why a call to the core didn't get its answer.
public enum CoreCallError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The core answered with an error.
    case core(CoreError)
    /// The connection ended before the answer came.
    case lost
    /// There is no connection to the core now.
    case notConnected
    /// Something on the connection broke the wire's rules; it was closed.
    case wire(WireError)
    /// No answer in the time allowed.
    case timedOut
    /// The answer didn't have the shape the contract gives it.
    case badAnswer(String)

    public var description: String {
        switch self {
        case .core(let error): "the core answered \(error.code): \(error.message)"
        case .lost: "the connection to the core ended before the answer"
        case .notConnected: "not connected to the core"
        case .wire(let error): "the connection broke the wire's rules (\(error))"
        case .timedOut: "the core didn't answer in time"
        case .badAnswer(let why): "the core's answer didn't fit: \(why)"
        }
    }
}

/// An answer to a call: its result, and the bytes of a binary frame when
/// the result announced one (`binary: true`).
public struct CoreAnswer: Sendable, Equatable {
    public let result: JSONValue
    public let binary: [UInt8]?

    public init(result: JSONValue, binary: [UInt8]? = nil) {
        self.result = result
        self.binary = binary
    }
}

/// What calls the core: one connection, or the connection that keeps
/// reconnecting.
public protocol CoreCaller: Sendable {
    func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer
    func notify(_ method: String, _ params: JSONValue?) async throws
}

extension CoreCaller {
    /// A method of the launcher's contract, its params and answer typed.
    public func call<M: ContractMethod>(_: M.Type, _ params: M.Params) async throws -> M.Result {
        let answer = try await call(M.name, try Contract.params(params))
        do {
            return try answer.result.decode(M.Result.self)
        } catch {
            throw CoreCallError.badAnswer("\(M.name): \(error)")
        }
    }

    /// One of the contract's notices.
    public func notify<N: ContractNotice>(_: N.Type, _ params: N.Params) async throws {
        try await notify(N.name, try Contract.params(params))
    }
}

/// One connection to the core, as a client: requests with ids and their
/// answers, a cancelled call told to the core (`cancel { id }`), and the
/// core's notifications handed on in order. When the connection ends, every
/// call still waiting fails with `.lost`.
public actor CoreSession: CoreCaller {
    private let channel: any ByteChannel
    private var reader = MessageReader(side: .client)
    private var nextId = 1
    private var waiting: [Int: CheckedContinuation<CoreAnswer, any Error>] = [:]
    /// Answers that announced a binary frame, until it comes.
    private var announced: [Int: JSONValue] = [:]
    private var ended: CoreCallError?
    private var reading: Task<Void, Never>?
    private var endWaiters: [CheckedContinuation<CoreCallError, Never>] = []
    private let noticeSink: AsyncStream<WireNotification>.Continuation

    /// The core's notifications, in the order they came; finishes with the
    /// connection.
    public nonisolated let notifications: AsyncStream<WireNotification>

    public init(channel: any ByteChannel) {
        self.channel = channel
        var sink: AsyncStream<WireNotification>.Continuation!
        notifications = AsyncStream(bufferingPolicy: .unbounded) { sink = $0 }
        noticeSink = sink
    }

    /// Starts reading what the core sends.
    public func start() {
        guard reading == nil, ended == nil else { return }
        reading = Task { await self.readAll() }
    }

    /// Whether the connection has ended, and why.
    public var end: CoreCallError? { ended }

    /// Waits until the connection ends, and says why (`.lost` when the
    /// other end closed, or it was closed here).
    public func untilEnded() async -> CoreCallError {
        if let ended { return ended }
        return await withCheckedContinuation { endWaiters.append($0) }
    }

    public func call(_ method: String, _ params: JSONValue? = nil) async throws -> CoreAnswer {
        if let ended { throw ended }
        try Task.checkCancellation()
        let id = nextId
        nextId += 1
        let bytes: [UInt8]
        do {
            bytes = try WireCodec.encode(.request(WireRequest(id: id, method: method, params: params)))
        } catch {
            throw CoreCallError.wire(error)
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CoreAnswer, any Error>) in
                waiting[id] = continuation
                do {
                    try channel.send(bytes)
                } catch {
                    waiting[id] = nil
                    continuation.resume(throwing: CoreCallError.lost)
                }
            }
        } onCancel: {
            Task { await self.cancelled(id) }
        }
    }

    public func notify(_ method: String, _ params: JSONValue? = nil) async throws {
        if let ended { throw ended }
        let bytes: [UInt8]
        do {
            bytes = try WireCodec.encode(.notification(WireNotification(method: method, params: params)))
        } catch {
            throw CoreCallError.wire(error)
        }
        do { try channel.send(bytes) } catch { throw CoreCallError.lost }
    }

    /// Closes the connection; calls still waiting fail with `.lost`.
    public func close() {
        finish(.lost)
    }

    /// A call whose task was cancelled: it fails at once, and the core is
    /// told, so it can stop the work and won't be answered for.
    private func cancelled(_ id: Int) {
        guard let continuation = waiting.removeValue(forKey: id) else { return }
        announced[id] = nil
        continuation.resume(throwing: CancellationError())
        try? notifyNow("cancel", ["id": .number(Double(id))])
    }

    private func notifyNow(_ method: String, _ params: JSONValue) throws {
        guard ended == nil else { return }
        try channel.send(try WireCodec.encode(.notification(WireNotification(method: method, params: params))))
    }

    private func readAll() async {
        do {
            for try await chunk in channel.incoming {
                guard ended == nil else { return }
                let incoming: [Incoming]
                do {
                    incoming = try reader.push(chunk)
                } catch {
                    finish(.wire(error))
                    return
                }
                for message in incoming { take(message) }
            }
            finish(.lost)
        } catch {
            finish(.lost)
        }
    }

    private func take(_ incoming: Incoming) {
        switch incoming {
        case .notification(let notification):
            noticeSink.yield(notification)
        case .response(let response):
            switch response.outcome {
            case .result(let result):
                if response.announcesBinary {
                    announced[response.id] = result
                } else {
                    waiting.removeValue(forKey: response.id)?.resume(returning: CoreAnswer(result: result))
                }
            case .error(let error):
                waiting.removeValue(forKey: response.id)?.resume(throwing: CoreCallError.core(error))
            }
        case .binary(let id, let bytes):
            guard let result = announced.removeValue(forKey: id) else { return }
            waiting.removeValue(forKey: id)?.resume(returning: CoreAnswer(result: result, binary: bytes))
        case .request:
            // A client's reader never hands one on.
            break
        }
    }

    private func finish(_ why: CoreCallError) {
        guard ended == nil else { return }
        ended = why
        channel.close()
        let calls = waiting
        waiting = [:]
        announced = [:]
        for (_, continuation) in calls { continuation.resume(throwing: why) }
        noticeSink.finish()
        for waiter in endWaiters { waiter.resume(returning: why) }
        endWaiters = []
        reading?.cancel()
    }
}
