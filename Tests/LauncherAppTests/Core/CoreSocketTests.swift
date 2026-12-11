#if canImport(AppKit)
import Darwin
import LauncherKit
import XCTest

@testable import LauncherApp

/// The connection to the core over a real Unix socket, against a fake core
/// served from this test process: checked by signature before `hello`,
/// killed and restarted, a squatter refused, a late `hello`, and the core
/// started when nothing answers.
@MainActor
final class CoreSocketTests: XCTestCase {
    /// What this test process alone meets: the fake core is served from it,
    /// so it stands where Offlane's signature will.
    static func ownTrust() throws -> CoreTrust {
        let requirement = try XCTUnwrap(PeerCheck.ownRequirement(), "the test process has no designated requirement")
        SpikeLog.note("core socket: the test process's requirement is \(requirement)")
        return .signed(requirement: requirement)
    }

    static let quick = CoreConnection.Options(
        helloTimeout: .milliseconds(500), backoff: Backoff(first: .milliseconds(20), limit: .milliseconds(100)))

    static let saf = SearchAnswer(sections: [
        ResultSection(heading: "Applications", items: [Item(id: "app:/Applications/Safari.app", source: "app", title: "Safari")]),
    ])

    func eventually(_ what: String, seconds: Double = 10, _ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }

    func testConnectsOnlyAfterTheSignatureCheck() async throws {
        let path = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": Self.saf]))
        let server = try FakeCoreServer(path: path, core: core)
        defer { server.stop() }
        let connection = CoreConnector.connection(trust: try Self.ownTrust(), hello: CoreHello(), path: { path }, options: Self.quick)
        await connection.start()
        let found = try await connection.search("saf", seq: 4)
        XCTAssertEqual(found.sections, Self.saf.sections)
        XCTAssertEqual(found.seq, 4)
        let methods = await core.methods
        XCTAssertEqual(methods.first, "hello")
        XCTAssertEqual(Set(methods), ["hello", "subscribe", Contract.Methods.Attach.name, Contract.Methods.NativeSearch.name])
        await connection.stop()
    }

    /// The core is killed mid-call and started again at the same path: the
    /// call fails clearly, the rows dim, and once it is back the connection
    /// is made again and what is shown is fetched again.
    func testKillAndRestart() async throws {
        let path = FakeCoreServer.temporaryPath()
        let first = FakeCore(scenario: FakeScenario(
            name: "t", searches: ["saf": Self.saf], delays: [Contract.Methods.NativeSearch.name: 10_000]))
        var server = try FakeCoreServer(path: path, core: first)
        let link = CoreLink(CoreConnector.connection(trust: try Self.ownTrust(), hello: CoreHello(), path: { path }, options: Self.quick))
        let results = ResultsModel()
        results.show(ResultsShown(query: "saf", sections: Self.saf.sections))
        var refetched: [CoreConnection.Refetch] = []
        link.onStatus.append { [weak link] _ in results.setAway(link?.isAway ?? false) }
        link.onRefetch.append { refetched.append($0) }
        link.start()
        try await eventually("connected") { link.status == .connected }

        let call = Task { try await link.connection.search("saf", seq: 1) }
        try await eventually("the search to reach the core") { await first.methods.contains(Contract.Methods.NativeSearch.name) }
        await server.stopAndWait()
        do {
            _ = try await call.value
            XCTFail("the call should have failed")
        } catch {
            XCTAssertEqual(error as? CoreCallError, .lost)
        }
        try await eventually("reconnecting") { link.status == .reconnecting }
        XCTAssertTrue(results.away)
        XCTAssertEqual(results.shown.rows.map(\.dimmed), [CoreAway.dimmed])
        XCTAssertEqual(results.shown.footer?.said, CoreAway.note)
        do {
            _ = try await link.connection.search("saf", seq: 2)
            XCTFail("no connection: the call should fail at once")
        } catch {
            XCTAssertEqual(error as? CoreCallError, .notConnected)
        }

        let second = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": Self.saf]))
        server = try FakeCoreServer(path: path, core: second)
        defer { server.stop() }
        try await eventually("connected again") { link.status == .connected }
        XCTAssertFalse(results.away)
        XCTAssertEqual(results.shown.rows.map(\.dimmed), [nil])
        XCTAssertEqual(refetched, [.reconnected])
        let found = try await link.connection.search("saf", seq: 3)
        XCTAssertEqual(found.seq, 3)
        await link.stop()
    }

    /// Something else serves the socket (signed ad hoc, as a squatter would
    /// be): refused, and sent nothing at all.
    func testSquatterIsRefusedAndSentNothing() async throws {
        let binary = try ChildProcess.compileSwift(Self.squatterSource, name: "squatter")
        let path = FakeCoreServer.temporaryPath()
        defer { unlink(path) }
        let squatter = try ChildProcess(binary.path, [path])
        defer { squatter.stop() }
        XCTAssertEqual(try squatter.line(), "ready")

        XCTAssertThrowsError(try CoreConnector.connect(path: path, trust: Self.ownTrust())) { error in
            guard case .refused(let why) = error as? CoreConnection.ConnectFailure else {
                return XCTFail("expected refused, got \(error)")
            }
            SpikeLog.note("core socket: squatter → \(why)")
        }
        XCTAssertThrowsError(try CoreConnector.connect(path: path, trust: .signed(requirement: CoreIdentity.requirement)))

        let connection = CoreConnector.connection(trust: try Self.ownTrust(), hello: CoreHello(), path: { path }, options: Self.quick)
        await connection.start()
        try await eventually("refused") {
            if case .refused = await connection.status { return true } else { return false }
        }
        await connection.stop()
        XCTAssertEqual(try squatter.line(timeout: 5), "accepted")
        // It printed what it read, if anything: nothing came.
        XCTAssertThrowsError(try squatter.line(timeout: 0.5))
    }

    /// A development core (unsigned) is let through on the same user, and
    /// `hello` carries the secret.
    func testDevelopmentTrust() async throws {
        let path = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: FakeScenario(name: "t"))
        let server = try FakeCoreServer(path: path, core: core)
        defer { server.stop() }
        let connection = CoreConnector.connection(
            trust: .development, hello: CoreHello(version: "1", developmentSecret: "s"), path: { path }, options: Self.quick)
        await connection.start()
        try await eventually("connected") { await connection.status == .connected }
        let hello = await core.received.first
        XCTAssertEqual(hello, .request(WireRequest(id: 1, method: "hello", params: CoreHello(version: "1", developmentSecret: "s").params)))
        XCTAssertEqual(CoreHello(version: "1", developmentSecret: "s").params.objectValue?["dev"], "s")
        let problems = await core.problems
        XCTAssertEqual(problems, [])
        await connection.stop()
        let packaged = CoreTrust.forThisLauncher(environment: [:])
        XCTAssertEqual(packaged.trust, .signed(requirement: CoreIdentity.requirement))
        XCTAssertTrue(packaged.hello.answersChallenge)
        XCTAssertNil(packaged.hello.developmentSecret)
        let development = CoreTrust.forThisLauncher(environment: ["OFFLANE_DEV_SECRET": "ab"])
        if !PeerCheck.selfIsTeamSigned() {
            XCTAssertEqual(development.trust, .development)
            XCTAssertEqual(development.hello.developmentSecret, "ab")
            XCTAssertFalse(development.hello.answersChallenge)
        }
    }

    /// `hello` answered late: a call waits for it. Never answered: given up
    /// on after its time, and tried again.
    func testLateHello() async throws {
        let path = FakeCoreServer.temporaryPath()
        let late = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": Self.saf], delays: ["hello": 250]))
        var server = try FakeCoreServer(path: path, core: late)
        let connection = CoreConnector.connection(trust: try Self.ownTrust(), hello: CoreHello(), path: { path }, options: Self.quick)
        await connection.start()
        try await eventually("hello sent") { await late.methods.contains("hello") }
        let found = try await connection.search("saf", seq: 1)
        XCTAssertEqual(found.sections, Self.saf.sections)
        await connection.stop()
        server.stop()

        let silent = FakeCore(scenario: FakeScenario(name: "t", delays: ["hello": 60_000]))
        server = try FakeCoreServer(path: path, core: silent)
        defer { server.stop() }
        let waiting = CoreConnector.connection(trust: try Self.ownTrust(), hello: CoreHello(), path: { path }, options: Self.quick)
        await waiting.start()
        try await eventually("hello sent") { await silent.methods.contains("hello") }
        try await eventually("given up and tried again") { await silent.methods.filter { $0 == "hello" }.count >= 2 }
        let status = await waiting.status
        XCTAssertNotEqual(status, .connected)
        await waiting.stop()
    }

    /// Nothing listens: the core is started (here, the fake core's server),
    /// once, then connected to.
    func testStartsTheCoreWhenNothingAnswers() async throws {
        let path = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: FakeScenario(name: "t"))
        final class Started: @unchecked Sendable {
            let lock = NSLock()
            var count = 0
            var server: FakeCoreServer?
        }
        let started = Started()
        let connection = CoreConnector.connection(
            trust: try Self.ownTrust(), hello: CoreHello(), path: { path },
            startCore: {
                started.lock.withLock {
                    started.count += 1
                    started.server = try? FakeCoreServer(path: path, core: core)
                }
            }, options: Self.quick)
        await connection.start()
        try await eventually("connected") { await connection.status == .connected }
        XCTAssertEqual(started.count, 1)
        await connection.stop()
        started.server?.stop()
    }

    /// Not inside Offlane.app (as in a test or a development build): the
    /// core isn't started from here.
    func testStarterNeedsTheContainingApp() {
        guard case .failure = CoreStarter.start(launcher: URL(fileURLWithPath: "/tmp/Offlane Launcher.app"), trust: .development)
        else { return XCTFail("started a core from outside Offlane.app") }
    }

    /// The socket's path for this person is the core's.
    func testSocketPathIsTheCoresRule() throws {
        let path = try CoreConnector.socketPath(environment: ["TMPDIR": "/tmp/x/"])
        let home = NSHomeDirectory()
        XCTAssertTrue(
            path == home + "/Library/Application Support/Offlane/run/core.sock" || path == "/tmp/x/offlane-\(getuid())/core.sock",
            path)
        XCTAssertEqual(try CoreConnector.socketPath(environment: ["OFFLANE_CORE_SOCKET": "/tmp/a.sock"]), "/tmp/a.sock")
    }

    /// Listens, says "ready", says "accepted" for its one connection, then
    /// prints anything it reads.
    static let squatterSource = """
        import Foundation
        let path = CommandLine.arguments[1]
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, size) }
        }
        guard bound == 0, listen(server, 4) == 0 else { print("failed \\(errno)"); exit(1) }
        Thread.detachNewThread {
            var first = true
            while true {
                let client = accept(server, nil, nil)
                guard client >= 0 else { return }
                if first { print("accepted"); fflush(stdout); first = false }
                Thread.detachNewThread {
                    var buffer = [UInt8](repeating: 0, count: 4096)
                    while true {
                        let n = read(client, &buffer, buffer.count)
                        if n <= 0 { return }
                        print("got \\(n)")
                        fflush(stdout)
                    }
                }
            }
        }
        print("ready")
        fflush(stdout)
        _ = readLine()
        """
}
#endif
