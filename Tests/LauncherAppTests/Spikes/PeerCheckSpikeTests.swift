#if canImport(AppKit)
import Darwin
import Security
import XCTest

@testable import LauncherApp

/// Connecting to a Unix socket, reading who serves it from the kernel
/// (LOCAL_PEERTOKEN), and checking that process's code signature against a
/// requirement. An Apple-signed server passes "anchor apple"; an ad-hoc
/// signed one, as a squatter would be, fails every requirement cleanly.
@MainActor
final class PeerCheckSpikeTests: XCTestCase {
    /// errSecCSReqFailed: signed and valid, but not what was asked for.
    static let requirementFailed: OSStatus = -67050
    /// What the launcher will ask of the core: Offlane's own signature. The
    /// team here is a stand-in until the core's identity is known.
    static let offlane = #"anchor apple generic and identifier "app.offlane.app" and certificate leaf[subject.OU] = "ABCDE12345""#

    static func socketPath() -> String {
        "/tmp/ofl-\(UUID().uuidString.prefix(8)).sock"
    }

    /// Waits for a server's socket file to appear, then connects.
    static func connect(_ path: String) throws -> UnixSocket {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: path), let socket = try? UnixSocket.connect(path: path) {
                return socket
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return try UnixSocket.connect(path: path)
    }

    func testAppleSignedServerPasses() throws {
        let path = Self.socketPath()
        defer { unlink(path) }
        let server = try ChildProcess("/usr/bin/nc", ["-lU", path])
        defer { server.stop() }
        let socket = try Self.connect(path)
        XCTAssertEqual(try socket.peerProcess(), server.pid)
        let token = try socket.peerToken()
        SpikeLog.note("spike peer: nc is \(PeerCheck.describe(token))")
        XCTAssertEqual(PeerCheck.check(token, requirement: "anchor apple"), .trusted)
        XCTAssertEqual(PeerCheck.check(token, requirement: Self.offlane), .refused(Self.requirementFailed))
    }

    func testAdHocServerIsRefused() throws {
        let binary = try ChildProcess.compileSwift(Self.serverSource, name: "socket-server")
        let path = Self.socketPath()
        defer { unlink(path) }
        let server = try ChildProcess(binary.path, [path])
        defer { server.stop() }
        XCTAssertEqual(try server.line(), "ready")
        let socket = try Self.connect(path)
        XCTAssertEqual(try socket.peerProcess(), server.pid)
        let token = try socket.peerToken()
        SpikeLog.note("spike peer: the ad-hoc server is \(PeerCheck.describe(token))")
        for requirement in ["anchor apple", "anchor apple generic", Self.offlane] {
            let verdict = PeerCheck.check(token, requirement: requirement)
            SpikeLog.note("spike peer: ad hoc against \(requirement) → \(verdict)")
            XCTAssertNotEqual(verdict, .trusted, requirement)
        }
    }

    /// The server went away after the connection: refused, not a crash.
    func testServerGoneIsRefused() throws {
        let path = Self.socketPath()
        defer { unlink(path) }
        let server = try ChildProcess("/usr/bin/nc", ["-lU", path])
        let socket = try Self.connect(path)
        let token = try socket.peerToken()
        server.stop()
        let verdict = PeerCheck.check(token, requirement: "anchor apple")
        SpikeLog.note("spike peer: a server that has gone → \(verdict)")
        XCTAssertNotEqual(verdict, .trusted)
    }

    func testBadRequirementIsRefused() throws {
        XCTAssertNotEqual(PeerCheck.check(audit_token_t(), requirement: "not a requirement ("), .trusted)
    }

    func testNoServer() {
        XCTAssertThrowsError(try UnixSocket.connect(path: Self.socketPath())) { error in
            XCTAssertEqual((error as? UnixSocket.Failure)?.code, ENOENT)
        }
        XCTAssertThrowsError(try UnixSocket.connect(path: "/tmp/" + String(repeating: "x", count: 200)))
    }

    /// A socket server compiled here, so signed ad hoc as a squatter would be.
    static let serverSource = """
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
        Thread.detachNewThread { while accept(server, nil, nil) >= 0 {} }
        print("ready")
        fflush(stdout)
        _ = readLine()
        """
}
#endif
