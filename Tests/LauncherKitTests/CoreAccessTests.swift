import Foundation
import Testing

@testable import LauncherKit

/// A core that knows none of the methods (one older than 1.18.0).
private struct UnknowingCore: CoreCaller {
    func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer {
        throw CoreError(code: ErrorCode.noMethod, message: "No \(method).")
    }

    func notify(_ method: String, _ params: JSONValue?) async throws {}

    func send(_ method: String, _ params: JSONValue?) async throws -> SentCall {
        SentCall { throw CoreError(code: ErrorCode.noMethod, message: "No \(method).") }
    }
}

/// A core that never answers.
private struct SilentCore: CoreCaller {
    func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer {
        try await Task.sleep(for: .seconds(60))
        throw CancellationError()
    }

    func notify(_ method: String, _ params: JSONValue?) async throws {}

    func send(_ method: String, _ params: JSONValue?) async throws -> SentCall {
        SentCall { try await call(method, params) }
    }
}

/// Posting keys, reading the selection and the Accessibility grant are
/// asked of Offlane's core (`launcher.postKeys`, `launcher.selectedText`,
/// `launcher.accessibility`), which holds the grant: the launcher has none.
@Suite(.serialized) struct CoreAccessTests {
    private func greeted(_ access: FakeScenario.Access) async throws -> (FakeCore, CoreSession) {
        let core = FakeCore(scenario: FakeScenario(name: "access", access: access))
        let session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try await session.call(CoreHello.method, CoreHello(version: "test").params)
        return (core, session)
    }

    @Test func keysTheSelectionAndTheGrantAreTheCores() async throws {
        let (core, session) = try await greeted(.init(trusted: true, selected: "a word"))
        let access = CoreAccess(session)
        #expect(await access.trusted())
        for keys in [PostedKeys.commandV, .commandC, .left, .delete, .space, .tab, .return] {
            #expect(await access.post(keys))
        }
        #expect(await core.posted == [.commandV, .commandC, .left, .delete, .space, .tab, .return])
        #expect(await access.selectedText(42) == "a word")
        #expect(await core.selectionAsked == [42])
        // Every message as the core's schema says.
        #expect(await core.problems.isEmpty)
    }

    /// Several keys go in one call, the list form, answered with how many
    /// were posted; one key in the one-key form; more than the core takes
    /// in one call, none.
    @Test func severalKeysInOneCall() async throws {
        let (core, session) = try await greeted(.init(trusted: true))
        let access = CoreAccess(session)
        let keys: [PostedKeys] = [.delete, .delete, .commandV, .space, .left]
        #expect(await access.post(keys) == 5)
        #expect(await access.post([.tab]) == 1)
        #expect(await access.post([]) == 0)
        #expect(await access.post(Array(repeating: .left, count: CoreAccess.maxKeys + 1)) == 0)
        #expect(await access.post(Array(repeating: .left, count: CoreAccess.maxKeys)) == CoreAccess.maxKeys)
        let calls = await core.postCalls
        #expect(calls.map(\.count) == [5, 1, CoreAccess.maxKeys])
        #expect(calls.map(\.list) == [true, false, true])
        #expect(await core.posted.prefix(6) == [.delete, .delete, .commandV, .space, .left, .tab])
        #expect(await core.problems.isEmpty)
    }

    /// The answer's count, read as at most what was sent; a yes for one
    /// key is one.
    @Test func whatTheAnswerCounts() {
        #expect(CoreAccess.posted(.number(3), of: 5) == 3)
        #expect(CoreAccess.posted(.number(9), of: 5) == 5)
        #expect(CoreAccess.posted(.number(-1), of: 5) == 0)
        #expect(CoreAccess.posted(.bool(true), of: 1) == 1)
        #expect(CoreAccess.posted(.bool(false), of: 1) == 0)
        #expect(CoreAccess.posted(.string("yes"), of: 1) == 0)
    }

    @Test func withoutTheGrantNothingIsPostedOrRead() async throws {
        let (core, session) = try await greeted(.init(trusted: false, selected: "a word"))
        let access = CoreAccess(session)
        #expect(await !access.trusted())
        #expect(await !access.post(.commandV))
        #expect(await access.selectedText(42) == nil)
        #expect(await core.posted.isEmpty)
        // Only looking: macOS isn't asked.
        #expect(await core.accessibilityAsks == 0)
    }

    @Test func askingHasTheCoreAskMacOS() async throws {
        let (core, session) = try await greeted(.init(trusted: false, allowsWhenAsked: true))
        let access = CoreAccess(session)
        #expect(await access.trusted(ask: true))
        #expect(await core.accessibilityAsks == 1)
        #expect(await access.trusted())
        #expect(await core.problems.isEmpty)
    }

    /// A core without the methods, none at all, or one that doesn't answer:
    /// a paste that failed, never a crash or a wait.
    @Test func aCoreThatCantIsANo() async {
        let callers: [(any CoreCaller)?] = [UnknowingCore(), SilentCore(), nil]
        for caller in callers {
            let access = CoreAccess(core: { caller }, answerMs: 50)
            let started = ContinuousClock.now
            #expect(await !access.post(.commandV))
            #expect(await access.selectedText(1) == nil)
            #expect(await !access.trusted())
            // Not the silent core's minute, however busy the machine is.
            #expect(ContinuousClock.now - started < .seconds(15))
        }
    }

    /// A key's round trip to the core: an expansion presses one after
    /// another, so each must be quick. The 15 ms budget is held against
    /// the core's own test server (the Mac build's end-to-end test); here,
    /// in memory and beside every other test, only a regression is caught.
    @Test func aKeysRoundTripIsQuick() async throws {
        let (_, session) = try await greeted(.init(trusted: true))
        let access = CoreAccess(session)
        _ = await access.post(.left)
        var times: [Duration] = []
        for _ in 0..<50 {
            let started = ContinuousClock.now
            #expect(await access.post(.left))
            times.append(ContinuousClock.now - started)
        }
        times.sort()
        let p95 = times[times.count * 95 / 100]
        #expect(p95 < .milliseconds(50), "p95 \(p95)")
    }
}

/// The launcher asks macOS for nothing that needs Accessibility: Offlane's
/// core does that. These are the calls it made itself before.
@Suite struct NoAccessibilityOfItsOwnTests {
    static let removed = [
        "AXIsProcessTrusted", "AXIsProcessTrustedWithOptions", "AXUIElementCopyAttributeValue",
        "AXUIElementCreateApplication", "AXUIElementSetMessagingTimeout", "kAXFocusedUIElementAttribute",
        "kAXSelectedTextAttribute", "kAXTrustedCheckOptionPrompt", "AXTrustedCheckOptionPrompt",
        "CGEventSource", "CGEvent(", "CGEventFlags", ".cghidEventTap", "CGKeyCode", "import ApplicationServices",
    ]

    @Test func theSourcesCallNoneOfIt() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 50)
        var found: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for name in Self.removed where text.contains(name) {
                found.append("\(file.lastPathComponent): \(name)")
            }
        }
        #expect(found.isEmpty, "\(found)")
    }
}
