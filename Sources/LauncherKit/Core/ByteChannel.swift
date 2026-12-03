import Foundation

/// One connection's bytes, both ways: a Unix socket to the core in the app,
/// or a pair in memory for tests and fixture mode.
public protocol ByteChannel: AnyObject, Sendable {
    /// Queues bytes to send, in order, without waiting for the other end.
    /// Throws once the channel is closed.
    func send(_ bytes: [UInt8]) throws(ChannelClosed)
    /// The bytes as they arrive, in chunks of any size; it finishes when the
    /// other end closes, and throws when reading fails. Read by one reader.
    var incoming: AsyncThrowingStream<[UInt8], any Error> { get }
    /// Closes both ways; the other end's `incoming` finishes.
    func close()
}

/// Sending on a channel that is closed.
public struct ChannelClosed: Error, Equatable, Sendable {
    public init() {}
}

/// Two ends of a connection in memory: what one sends, the other reads.
public final class MemoryChannel: ByteChannel, @unchecked Sendable {
    private let lock: NSLock
    private let state: Shared
    private let side: Int
    public let incoming: AsyncThrowingStream<[UInt8], any Error>

    private final class Shared: @unchecked Sendable {
        var continuations: [AsyncThrowingStream<[UInt8], any Error>.Continuation?] = [nil, nil]
        var closed = false
    }

    private init(lock: NSLock, state: Shared, side: Int) {
        self.lock = lock
        self.state = state
        self.side = side
        var continuation: AsyncThrowingStream<[UInt8], any Error>.Continuation!
        incoming = AsyncThrowingStream(bufferingPolicy: .unbounded) { continuation = $0 }
        state.continuations[side] = continuation
    }

    /// A connected pair: the client's end and the server's.
    public static func pair() -> (client: MemoryChannel, server: MemoryChannel) {
        let lock = NSLock()
        let state = Shared()
        return (MemoryChannel(lock: lock, state: state, side: 0), MemoryChannel(lock: lock, state: state, side: 1))
    }

    public func send(_ bytes: [UInt8]) throws(ChannelClosed) {
        lock.lock()
        defer { lock.unlock() }
        guard !state.closed else { throw ChannelClosed() }
        state.continuations[1 - side]?.yield(bytes)
    }

    public func close() {
        lock.lock()
        let ends = state.closed ? [] : state.continuations
        state.closed = true
        lock.unlock()
        for end in ends { end?.finish() }
    }

    public var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return state.closed
    }
}
