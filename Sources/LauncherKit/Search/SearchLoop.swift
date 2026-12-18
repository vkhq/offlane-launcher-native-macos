import Foundation

/// Asks the core again and again for the latest of something (a search, ⌘K's
/// list for a filter): each new ask cancels the one before (the core is told,
/// so it stops that work), and only the latest ask's answer is handed on.
@MainActor
public final class LatestCall<Answer: Sendable> {
    private var running: Task<Void, Never>?
    /// Counts asks: an answer for an older one is dropped.
    public private(set) var turn = 0
    /// The latest answer, as it comes.
    public var onAnswer: (Answer) -> Void = { _ in }
    /// A call that failed (other than by being cancelled).
    public var onError: (any Error) -> Void = { _ in }

    public init() {}

    /// Asks with `call`, in place of any ask still under way.
    public func ask(_ call: @escaping @Sendable () async throws -> Answer) {
        turn += 1
        let mine = turn
        running?.cancel()
        running = Task { @MainActor [weak self] in
            do {
                let answer = try await call()
                guard let self, mine == self.turn, !Task.isCancelled else { return }
                self.onAnswer(answer)
            } catch is CancellationError {
            } catch {
                guard let self, mine == self.turn else { return }
                self.onError(error)
            }
        }
    }

    /// Stops the ask under way; an answer still coming is dropped.
    public func stop() {
        turn += 1
        running?.cancel()
        running = nil
    }
}

/// The search loop: each edit of the field asks the core
/// (`launcher.native.search { text, seq }`), cancelling the search before;
/// rows the core finds later come on `launcher:native-results` with the
/// same `seq`. What is handed on is always an answer for the latest
/// text, each part later than the last: an answer for older text, or an
/// older part, is dropped. The rows are drawn as the core orders them; the
/// launcher merges and ranks nothing. Until the new answer comes, the last
/// one stays drawn, so rows don't blink out on each keystroke.
@MainActor
public final class SearchLoop {
    public struct Answer: Sendable, Equatable {
        /// What was typed, as asked.
        public let text: String
        public let search: SearchAnswer
    }

    private let core: any CoreCaller
    private let call = LatestCall<SearchAnswer>()
    /// Writes each search in turn, off the main actor.
    private let writes = InOrderCalls()
    /// The seq of the latest search asked.
    public private(set) var seq = 0
    /// What the latest search was for.
    public private(set) var text = ""
    /// The latest part handed on for `seq`; -1, none yet.
    private var part = -1
    /// The seq of the search last answered (or failed, or stopped).
    private var answered = 0
    /// Whether the latest search's answer is still to come: rows drawn now
    /// are about to be replaced.
    public var isWaiting: Bool { answered != seq }
    /// An answer for the latest text, as it comes.
    public var onAnswer: (Answer) -> Void = { _ in }
    public var onError: (any Error) -> Void = { _ in }
    /// Times each search, when the dev build's trace is on; nil, nothing
    /// is timed and the request carries no `traceId`.
    public var trace: LauncherTrace?
    /// When the key that changes the text next went down (epoch ms), for
    /// the trace; taken by the next search.
    public var keyAt: Double?
    /// The search written whose first answer hasn't come, and when it was
    /// asked (ms, `now`).
    private var flying: (seq: Int, since: Double)?
    /// Whether the latest text waits for the search under way: keys
    /// typed faster than the core answers don't pile a search each up in
    /// it, every one waiting behind the last. The latest text is asked
    /// once that answer comes, or `holdMs` after it was asked (it is then
    /// cancelled, the core told), whichever is first. `heldAt`: its key's
    /// time, for the trace.
    private var held = false
    private var heldAt: Double?
    private var holdTimer: Task<Void, Never>?
    /// How long a search under way holds the next one at most: about a
    /// search's time in the core, so a slow one (a first letter's) is
    /// cancelled rather than waited for.
    public var holdMs = 40.0
    /// How long the keys pause before a held text is asked: keys faster
    /// than this (a burst, as when the main thread was busy or text is
    /// typed for the person) are asked once, after the last, which then
    /// finds no earlier search still under way in the core. A person's
    /// keys are 50 ms apart or more, and a text held for a search under
    /// way waits only for its answer.
    public var quietMs = 8.0
    /// When the field's text last changed (ms, `now`).
    private var lastKey: Double?
    private var quietTimer: Task<Void, Never>?
    /// Milliseconds on a clock that only goes forward.
    public var now: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }

    public init(core: any CoreCaller) {
        self.core = core
        call.onAnswer = { [weak self] found in self?.take(found, seq: found.seq) }
        call.onError = { [weak self] error in
            guard let self else { return }
            answered = seq
            onError(error)
        }
    }

    /// The field's text changed: the core is asked for it, at once or
    /// once the search under way has its answer (`held`). The request is
    /// written, and its answer read and decoded, off the main actor (in the
    /// order asked), so neither waits for the main thread; only the answer
    /// handed on does.
    public func search(_ text: String) {
        seq += 1
        part = -1
        self.text = text
        let at = keyAt
        keyAt = nil
        let key = now()
        let quick = lastKey.map { key - $0 < quietMs } ?? false
        lastKey = key
        // Held until the keys pause: this key moves the pause on.
        if held, quietTimer != nil {
            heldAt = at
            return
        }
        // A key right after another: held until the keys pause, so a
        // burst's searches don't queue in the core ahead of its last.
        if quick, flying == nil {
            held = true
            heldAt = at
            waitQuiet(until: key + quietMs)
            return
        }
        if let flying, now() - flying.since < holdMs {
            held = true
            heldAt = at
            guard holdTimer == nil else { return }
            let wait = flying.since + holdMs - now()
            holdTimer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(max(1, Int(wait.rounded(.up)))))
                guard let self, !Task.isCancelled else { return }
                holdTimer = nil
                sendHeld()
            }
            return
        }
        send(at: at)
    }

    /// Asks for the latest text, in place of any search under way.
    private func send(at: Double?) {
        held = false
        heldAt = nil
        holdTimer?.cancel()
        holdTimer = nil
        quietTimer?.cancel()
        quietTimer = nil
        let seq = seq
        let core = core
        let trace = trace
        let id = trace?.begin(text, at: at)
        let params = Contract.NativeSearchParams(text: text, seq: seq, traceId: id)
        flying = (seq, now())
        let pending = writes.start { () async throws -> @Sendable () async throws -> SearchAnswer in
            let method = Contract.Methods.NativeSearch.self
            let sent = try await core.send(method.name, try Contract.params(params))
            if let trace, let id { trace.stamp(.toSocket, id: id) }
            return {
                let answer = try await sent.answer()
                if let trace, let id { trace.stamp(.answered, id: id) }
                let wire: Contract.NativeSearchAnswer
                do {
                    wire = try answer.result.decode(method.Result.self)
                } catch {
                    throw CoreCallError.badAnswer("\(method.name): \(error)")
                }
                var found = SearchAnswer(wire)
                if let trace, let id { trace.stamp(.fromSocket, id: id) }
                // Answered for this ask, whatever seq it carries.
                found.seq = seq
                return found
            }
        }
        call.ask { [weak self] in
            do {
                let found = try await pending.answer()
                await self?.landed(seq)
                return found
            } catch {
                await self?.landed(seq)
                throw error
            }
        }
    }

    /// The search asked as `seq` has its answer (or failed): a text held
    /// for it is asked now.
    private func landed(_ seq: Int) {
        guard flying?.seq == seq else { return }
        flying = nil
        sendHeld()
    }

    private func sendHeld() {
        guard held else { return }
        if let lastKey, now() - lastKey < quietMs {
            waitQuiet(until: lastKey + quietMs)
            return
        }
        send(at: heldAt)
    }

    /// The held text is asked once the keys have paused (`quietMs`),
    /// looked at again then in case another key came meanwhile.
    private func waitQuiet(until: Double) {
        quietTimer?.cancel()
        let wait = until - now()
        quietTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(max(1, Int(wait.rounded(.up)))))
            guard let self, !Task.isCancelled else { return }
            quietTimer = nil
            sendHeld()
        }
    }

    /// Nothing waits for a search under way any more.
    private func unhold() {
        flying = nil
        held = false
        quietTimer?.cancel()
        quietTimer = nil
        heldAt = nil
        holdTimer?.cancel()
        holdTimer = nil
    }

    /// What to show before anything is typed, as the panel shows: taken as
    /// the answer to a search for no text.
    public func showing(_ found: SearchAnswer) {
        call.stop()
        unhold()
        seq += 1
        part = -1
        text = ""
        var found = found
        found.seq = seq
        take(found, seq: seq)
    }

    /// An event from the core: a later part of a search's answer, if it is
    /// one for the latest search.
    public func take(event topic: String, data: JSONValue) {
        guard topic == SearchAnswer.topic else { return }
        // A part for an older search is left before it is decoded: a newer
        // key made it moot.
        if let partSeq = data.objectValue?["seq"]?.safeInteger, partSeq != seq { return }
        guard let found = try? data.decode(SearchAnswer.self) else {
            ContractLog.note("\(topic) without a whole answer, left alone")
            return
        }
        take(found, seq: found.seq)
    }

    /// The connection came back, or fell behind: the latest search is asked
    /// again.
    public func refetch() {
        unhold()
        search(text)
    }

    /// The panel hid: the search under way is stopped, and anything still
    /// coming for it dropped.
    public func stop() {
        call.stop()
        unhold()
        trace?.flush()
        seq += 1
        answered = seq
        part = -1
        text = ""
    }

    private func take(_ found: SearchAnswer, seq: Int) {
        guard seq == self.seq, found.part > part else { return }
        part = found.part
        answered = seq
        onAnswer(Answer(text: text, search: found))
    }
}
