import Foundation

/// Calls to the core started from the main actor without waiting for it:
/// each is written after every call started before it (the core takes a
/// connection's requests in the order they come), on a task of its own, and
/// its answer is waited for and read there too. A busy main thread holds up
/// neither the request nor the reading of its answer; only handing the
/// answer on needs it.
public final class InOrderCalls: Sendable {
    private struct Job: Sendable {
        let run: @Sendable () async -> Void
    }

    private let jobs: AsyncStream<Job>.Continuation

    public init() {
        let (stream, jobs) = AsyncStream.makeStream(of: Job.self, bufferingPolicy: .unbounded)
        self.jobs = jobs
        // A person waits on each call: its tasks run ahead of background
        // work.
        Task.detached(priority: .high) {
            for await job in stream { await job.run() }
        }
    }

    deinit { jobs.finish() }

    /// Starts a call: `send` writes it, once those started before are
    /// written, and gives what reads its answer, which is then read without
    /// holding up the calls after it. A call cancelled before it is written
    /// isn't written at all.
    public func start<Answer: Sendable>(
        _ send: @escaping @Sendable () async throws -> @Sendable () async throws -> Answer
    ) -> PendingCall<Answer> {
        let pending = PendingCall<Answer>()
        jobs.yield(Job {
            guard !pending.isCancelled else {
                pending.finish(.failure(CancellationError()))
                return
            }
            let read: @Sendable () async throws -> Answer
            do {
                read = try await send()
            } catch {
                pending.finish(.failure(error))
                return
            }
            // Always read, even if cancelled meanwhile: reading a cancelled
            // call is what tells the core to stop it.
            pending.reading(Task.detached(priority: .high) {
                do {
                    pending.finish(.success(try await read()))
                } catch {
                    pending.finish(.failure(error))
                }
            })
        })
        return pending
    }
}

/// A call started with `InOrderCalls`, its answer still to come.
public final class PendingCall<Answer: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Answer, any Error>?
    private var waiters: [CheckedContinuation<Answer, any Error>] = []
    private var cancelled = false
    private var reader: Task<Void, Never>?

    var isCancelled: Bool { lock.withLock { cancelled } }

    /// The answer, once read. Cancelling the task that waits cancels the
    /// call: it isn't written if it hasn't been, and the core is told if it
    /// has.
    public func answer() async throws -> Answer {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Answer, any Error>) in
                lock.lock()
                if let result {
                    lock.unlock()
                    waiter.resume(with: result)
                } else {
                    waiters.append(waiter)
                    lock.unlock()
                }
            }
        } onCancel: {
            cancel()
        }
    }

    /// Stops the call.
    public func cancel() {
        let reader = lock.withLock {
            cancelled = true
            return self.reader
        }
        reader?.cancel()
    }

    fileprivate func reading(_ task: Task<Void, Never>) {
        let stop = lock.withLock {
            reader = task
            return cancelled
        }
        if stop { task.cancel() }
    }

    fileprivate func finish(_ outcome: Result<Answer, any Error>) {
        let waiting: [CheckedContinuation<Answer, any Error>] = lock.withLock {
            guard result == nil else { return [] }
            result = outcome
            let all = waiters
            waiters = []
            return all
        }
        for waiter in waiting { waiter.resume(with: outcome) }
    }
}
