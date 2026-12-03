import Foundation
import Testing

@testable import LauncherKit

/// The socket's path against the core's own `socketPath` and Node's
/// `os.tmpdir()` (scripts/gen-golden-socket.mjs over reference/offlane-core).
struct CoreSocketPathTests {
    static let golden: JSONObject = try! JSONText.parse(Array(Fixtures.data("golden/socket.json"))).objectValue!

    @Test func constantsAreTheCores() {
        #expect(Self.golden["limit"]?.safeInteger == CoreSocketPath.maxBytes)
        #expect(Self.golden["socketName"]?.stringValue == CoreSocketPath.socketName)
    }

    @Test func pathsAreTheCores() throws {
        let cases = try #require(Self.golden["paths"]?.arrayValue)
        #expect(cases.count > 30)
        for value in cases {
            let c = try #require(value.objectValue)
            let userData = try #require(c["userData"]?.stringValue)
            let tmpdir = try #require(c["tmpdir"]?.stringValue)
            let uid = try #require(c["uid"]?.safeInteger)
            let got: String
            do {
                got = try CoreSocketPath.path(userData: userData, tmpdir: tmpdir, uid: uid)
            } catch .tooLong {
                got = "refused: too-long"
            } catch .badUserId {
                got = "refused: uid"
            }
            let want = c["path"]?.stringValue ?? "refused: \(c["refused"]?.stringValue ?? "?")"
            #expect(got == want, "\(userData) | \(tmpdir) | \(uid)")
        }
    }

    @Test func temporaryFolderIsNodes() throws {
        let cases = try #require(Self.golden["tmpdirs"]?.arrayValue)
        for value in cases {
            let c = try #require(value.objectValue)
            var environment: [String: String] = [:]
            for (key, value) in try #require(c["env"]?.objectValue) { environment[key] = value.stringValue }
            #expect(CoreSocketPath.tmpdir(environment: environment) == c["tmpdir"]?.stringValue, "\(environment)")
        }
    }

    @Test func dataFolderIsUnderHome() throws {
        #expect(
            CoreSocketPath.userData(home: "/Users/someone")
                == "/Users/someone/Library/Application Support/Offlane"
        )
        #expect(
            try CoreSocketPath.path(userData: CoreSocketPath.userData(home: "/Users/someone/"), tmpdir: "/t", uid: 501)
                == "/Users/someone/Library/Application Support/Offlane/run/core.sock"
        )
    }

    @Test func normalizeAsNode() {
        for (given, want) in [
            ("", "."), ("/", "/"), ("a/", "a/"), ("./", "./"), ("..", ".."), ("a/..", "."), ("a/../", "./"),
            ("/..", "/"), ("/a/../..", "/"), ("../a/../../b", "../../b"), ("//a//b/", "/a/b/"), ("/a/./b/.", "/a/b"),
        ] {
            #expect(PosixPath.normalize(given) == want, "\(given)")
        }
        #expect(PosixPath.join("", "") == ".")
        #expect(PosixPath.join("/a", "", "b") == "/a/b")
    }
}
