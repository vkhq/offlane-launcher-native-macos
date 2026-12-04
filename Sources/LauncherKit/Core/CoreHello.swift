import Foundation

/// What the launcher says first on every connection, once the server has
/// been found to be the core: `hello` as the core's schema has it
/// (`Contract.Hello`): the wire versions it speaks, who it is (`launcher`),
/// its version and build, and how it proves it is Offlane's launcher.
///
/// The core opens each connection with a challenge. Since release 1.6.0:
/// - a **development** launcher (run against a core from a checkout) sends
///   the development secret in `dev` and says it is a development build; it
///   doesn't wait for the challenge, and never writes the secret anywhere;
/// - a **packaged** launcher (inside Offlane.app) waits for the challenge,
///   reads its own secret from the login keychain (`LauncherSecretSource`)
///   and sends `proof`: the HMAC of the challenge under it
///   (`LauncherProof`). The secret is read afresh for each connection, as
///   erasing Offlane's data replaces it.
public struct CoreHello: Sendable {
    public static let method = Contract.Connection.helloMethod
    /// The principal the launcher asks to be.
    public static let client = "launcher"

    /// How the launcher proves itself.
    public enum Credential: Sendable {
        /// Nothing: a fake core, or a test.
        case none
        /// The development secret, as hex, for a development core only.
        case development(String)
        /// The launcher's own secret, read when a challenge is answered.
        case launcherSecret(any LauncherSecretSource)
    }

    public let version: String
    public let credential: Credential

    public init(version: String = LauncherKit.version, developmentSecret: String? = nil) {
        self.version = version
        credential = developmentSecret.map { .development($0) } ?? .none
    }

    public init(version: String = LauncherKit.version, launcherSecret: any LauncherSecretSource) {
        self.version = version
        credential = .launcherSecret(launcherSecret)
    }

    /// The development secret, as hex, for a development core only.
    public var developmentSecret: String? {
        if case .development(let secret) = credential { secret } else { nil }
    }

    /// Whether `hello` waits for the core's challenge, to answer it.
    public var answersChallenge: Bool {
        if case .launcherSecret = credential { true } else { false }
    }

    /// `hello`'s params, with `proof` when one is given.
    public func hello(proof: String? = nil) -> Contract.Hello {
        Contract.Hello(
            protocol: [Contract.protocolRange.lowerBound, Contract.protocolRange.upperBound],
            client: Self.client, version: version,
            build: developmentSecret == nil ? .packaged : .development, proof: proof, dev: developmentSecret)
    }

    public var hello: Contract.Hello { hello() }

    public var params: JSONValue { (try? JSONValue(encoding: hello)) ?? .null }

    /// `hello`'s params answering `challenge`: with the proof made with the
    /// launcher's secret, read now. Without a secret to answer with, the
    /// same as `params`.
    public func params(answering challenge: Contract.Connection.Challenge) throws(LauncherSecretError) -> JSONValue {
        guard case .launcherSecret(let source) = credential else { return params }
        let secret = try source.read()
        let proof: String
        do {
            proof = try LauncherProof.proof(secret: secret, challenge: challenge)
        } catch {
            switch error {
            case .secretSize(let size): throw .wrongSize(size)
            case .badNonce: throw .badChallenge
            }
        }
        return (try? JSONValue(encoding: hello(proof: proof))) ?? .null
    }
}

/// Where a packaged launcher's own secret comes from: on the Mac, the item
/// in the person's login keychain that the core makes
/// (`Contract.Connection.LauncherSecret`); in tests, a fake. A read that
/// would need the person to be asked fails instead.
public protocol LauncherSecretSource: Sendable {
    func read() throws(LauncherSecretError) -> [UInt8]
}

/// Why the launcher couldn't answer the challenge. Each is shown as the
/// panel's "can't connect", with this as the reason in the log.
public enum LauncherSecretError: Error, Equatable, Sendable {
    /// There is no item: the core hasn't made it yet, or Offlane was never
    /// opened.
    case missing
    /// Reading it would need the person to be asked: this launcher isn't on
    /// its access list (not the one inside Offlane.app, or signed
    /// otherwise), or the keychain is locked.
    case notAllowed
    /// The keychain answered something else (its status code).
    case unreadable(Int32)
    /// The item doesn't hold 32 bytes.
    case wrongSize(Int)
    /// The challenge's nonce wasn't 32 bytes of hex.
    case badChallenge

    public var reason: String {
        switch self {
        case .missing: "Offlane Launcher's key isn't in the keychain yet. Opening Offlane makes it."
        case .notAllowed: "Offlane Launcher can't read its key from the keychain without asking: the keychain is locked, or this copy isn't the one inside Offlane.app."
        case .unreadable(let status): "Offlane Launcher couldn't read its key from the keychain (\(status))."
        case .wrongSize(let size): "Offlane Launcher's key in the keychain is \(size) bytes, not 32."
        case .badChallenge: "Offlane's challenge couldn't be read."
        }
    }
}

/// Who the core must be: the code requirement the server at the socket is
/// checked against before `hello` is sent. Made as the core makes the
/// requirements it holds its own clients to (`requirementsFor` in its
/// `src/native/peer.ts`): signed through Apple by Offlane's team, and the
/// identifier of Offlane's own binary, which the core runs as.
///
/// These are Offlane's real team and identifier, and are set here only. The
/// identifier is also `Offlane.app`'s bundle identifier, which Launch
/// Services finds it by.
public enum CoreIdentity {
    /// Offlane's Apple team.
    public static let team = "JXN3BBVV75"
    /// The signing identifier of Offlane's own binary (the core runs as
    /// `Offlane.app/Contents/MacOS/Offlane --core`).
    public static let identifier = "app.offlane.desktop"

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
