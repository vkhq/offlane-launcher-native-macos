import Foundation

/// What the launcher says first on every connection, once the server has
/// been found to be the core: `hello` as core release 1.5.0's schema has it
/// (`Contract.Hello`): the wire versions it speaks, who it is (`launcher`),
/// its version and build. Against a development core (unsigned, so its peer
/// can't be told by signature) it also gives the development secret, which
/// it never writes anywhere, and says it is a development build.
///
/// The core sends a challenge first. Release 1.5.0 has the launcher
/// principal (`client: "launcher"`, scopes `catalog.read` and `launcher`):
/// a development core takes the development secret as proof; a packaged
/// one wants the HMAC of the challenge under the app's secret, which the
/// launcher has no way to read yet (a request for the core, with
/// shipping).
public struct CoreHello: Sendable, Equatable {
    public static let method = Contract.Connection.helloMethod
    /// The principal the launcher asks to be.
    public static let client = "launcher"

    public let version: String
    /// The development secret, as hex, for a development core only.
    public let developmentSecret: String?

    public init(version: String = LauncherKit.version, developmentSecret: String? = nil) {
        self.version = version
        self.developmentSecret = developmentSecret
    }

    /// `hello`'s params.
    public var hello: Contract.Hello {
        Contract.Hello(
            protocol: [Contract.protocolRange.lowerBound, Contract.protocolRange.upperBound],
            client: Self.client, version: version,
            build: developmentSecret == nil ? .packaged : .development, dev: developmentSecret)
    }

    public var params: JSONValue { (try? JSONValue(encoding: hello)) ?? .null }
}

/// Who the core must be: the code requirement the server at the socket is
/// checked against before `hello` is sent. Made as the core makes the
/// requirements it holds its own clients to (`requirementsFor` in its
/// `src/native/peer.ts`): signed through Apple by Offlane's team, and the
/// identifier of Offlane's own binary, which the core runs as.
///
/// The team and identifier here are **stand-ins**: Offlane's real ones are
/// set here, and only here, once known.
public enum CoreIdentity {
    /// Offlane's Apple team: stand-in.
    public static let team = "ABCDE12345"
    /// The signing identifier of Offlane's own binary (the core runs as
    /// `Offlane.app/Contents/MacOS/Offlane --core`): stand-in.
    public static let identifier = "app.offlane.app"

    /// The requirement in the code requirement language.
    public static var requirement: String { requirement(team: team, identifier: identifier) }

    /// The core's own form: `anchor apple generic and certificate
    /// leaf[subject.OU] = "<team>" and identifier "<id>"`.
    public static func requirement(team: String, identifier: String) -> String {
        "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
    }

    /// Whether a team and identifier can go inside a requirement's text, by
    /// the core's own rules (a quote there could change what it asks for).
    public static func fits(team: String, identifier: String) -> Bool {
        let teamOK = team.utf8.count == 10 && team.utf8.allSatisfy { (0x41...0x5A).contains($0) || (0x30...0x39).contains($0) }
        let word: (Substring) -> Bool = { part in
            !part.isEmpty && part.utf8.allSatisfy {
                (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D
            }
        }
        let parts = identifier.split(separator: ".", omittingEmptySubsequences: false)
        return teamOK && identifier.utf8.count <= 200 && parts.allSatisfy(word)
    }
}

/// Where Offlane.app is, from where the launcher runs: it is shipped as
/// `Offlane.app/Contents/Library/LoginItems/Offlane Launcher.app`.
public enum ContainingApp {
    /// The containing app's path, or nil when the launcher isn't inside one
    /// (a development build run on its own).
    public static func offlaneApp(launcherBundle path: String) -> String? {
        let parts = PosixPath.normalize(path).split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 5, parts[parts.count - 1].hasSuffix(".app"),
              parts[parts.count - 2] == "LoginItems", parts[parts.count - 3] == "Library",
              parts[parts.count - 4] == "Contents", parts[parts.count - 5].hasSuffix(".app")
        else { return nil }
        return "/" + parts.dropLast(4).joined(separator: "/")
    }

    /// The program that starts the core, inside the containing app.
    public static func coreExecutable(offlaneApp: String) -> String {
        PosixPath.join(offlaneApp, "Contents/MacOS/Offlane")
    }

    /// Its arguments: the core alone, without the app's windows.
    public static let coreArguments = ["--core"]
}
