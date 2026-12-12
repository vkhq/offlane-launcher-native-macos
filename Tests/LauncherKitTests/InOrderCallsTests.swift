import Foundation
import Testing

@testable import LauncherKit

/// What each call did, in order, read from any thread.
private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    func add(_ entry: String) { lock.withLock { entries.append(entry) } }
    var all: [String] { lock.withLock { entries } }
}

struct InOrderCallsTests {
    /// Calls are written in the order started, each written before the
    /// one after it even when its answer comes last.
    @Test func writtenInOrderAnsweredAsTheyCome() async throws {
        let calls = InOrderCalls()
        let log = Log()
        var pending: [PendingCall<String>] = []
        // Answers far enough apart that a slow, busy runner (writes queued
        // behind each other) can't put them in another order.
        for (name, ms) in [("s", 300), ("sa", 150), ("saf", 0)] {
            pending.append(calls.start {
                // A write that takes a moment, so a later one would overtake it.
                try await Task.sleep(for: .milliseconds(ms / 30))
                log.add("wrote \(name)")
                return {
                    try await Task.sleep(for: .milliseconds(ms))
                    log.add("read \(name)")
                    return name
                }
            })
        }
        var answers: [String] = []
        for call in pending { answers.append(try await call.answer()) }
        #expect(answers == ["s", "sa", "saf"])
        let all = log.all
        #expect(all.filter { $0.hasPrefix("wrote") } == ["wrote s", "wrote sa", "wrote saf"])
        #expect(all.filter { $0.hasPrefix("read") } == ["read saf", "read sa", "read s"])
    }

    /// A call cancelled before it is written isn't written; one cancelled
    /// while its answer is coming stops reading it.
    @Test func cancelled() async throws {
        let calls = InOrderCalls()
        let log = Log()
        let first = calls.start { () async throws -> @Sendable () async throws -> String in
            try? await Task.sleep(for: .milliseconds(100))
            log.add("wrote first")
            return {
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    log.add("first stopped")
                    throw error
                }
                return "first"
            }
        }
        let second = calls.start { () async throws -> @Sendable () async throws -> String in
            log.add("wrote second")
            return { "second" }
        }
        second.cancel()
        let waiting = Task { try await first.answer() }
        try await Task.sleep(for: .milliseconds(200))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        await #expect(throws: CancellationError.self) { try await second.answer() }
        let deadline = Date().addingTimeInterval(5)
        while !log.all.contains("first stopped"), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(log.all == ["wrote first", "first stopped"])
    }
}
