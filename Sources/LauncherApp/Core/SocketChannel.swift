#if canImport(AppKit)
import Darwin
import Foundation
import LauncherKit

/// A connection's bytes over a Unix socket: read on a thread of its own as
/// they arrive, written in order on a queue of its own, so neither waits on
/// the caller.
final class SocketChannel: ByteChannel, @unchecked Sendable {
    let socket: UnixSocket
    let incoming: AsyncThrowingStream<[UInt8], any Error>
    private let writes = DispatchQueue(label: "app.offlane.launcher.socket-writes")
    private let lock = NSLock()
    private var closed = false

    init(_ socket: UnixSocket) {
        self.socket = socket
        let (incoming, continuation) = AsyncThrowingStream.makeStream(
            of: [UInt8].self, throwing: (any Error).self, bufferingPolicy: .unbounded)
        self.incoming = incoming
        // The thread holds the socket, so its descriptor stays open (and
        // isn't reused) until reading has stopped.
        let thread = Thread {
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(socket.descriptor, $0.baseAddress, $0.count) }
                if count > 0 {
                    continuation.yield(Array(buffer[0..<count]))
                } else if count < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            continuation.finish()
        }
        thread.name = "Offlane Launcher: core socket"
        // A person waits on what it reads: it runs as soon as the answer
        // comes, not after other work.
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func send(_ bytes: [UInt8]) throws(ChannelClosed) {
        lock.lock()
        let isClosed = closed
        lock.unlock()
        guard !isClosed else { throw ChannelClosed() }
        guard !bytes.isEmpty else { return }
        writes.async { [self] in
            var offset = 0
            while offset < bytes.count {
                let count = bytes.withUnsafeBytes { raw in
                    Darwin.write(socket.descriptor, raw.baseAddress! + offset, raw.count - offset)
                }
                if count > 0 {
                    offset += count
                } else if count < 0 && errno == EINTR {
                    continue
                } else {
                    close()
                    return
                }
            }
        }
    }

    /// Shuts the socket both ways: the reader here and the other end both
    /// see it end. The descriptor is closed once nothing holds the socket.
    func close() {
        lock.lock()
        let was = closed
        closed = true
        lock.unlock()
        guard !was else { return }
        shutdown(socket.descriptor, SHUT_RDWR)
    }
}

/// Who the server at the socket must be before anything is sent to it.
enum CoreTrust: Sendable, Equatable {
    /// A packaged core: its running code must meet this requirement.
    case signed(requirement: String)
    /// A development core, unsigned: it need only run as this user, and
    /// `hello` carries the development secret.
    case development

    /// How this launcher trusts the core, and what it says in `hello`. The
    /// development secret is read from `OFFLANE_DEV_SECRET`, and only a
    /// launcher not signed by a team (a development build) uses it; it is
    /// never written anywhere. Otherwise the launcher is a packaged one: it
    /// answers the core's challenge with its own secret, read from the login
    /// keychain for each connection (`KeychainLauncherSecret`).
    static func forThisLauncher(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        launcherSecret: any LauncherSecretSource = KeychainLauncherSecret()
    ) -> (trust: CoreTrust, hello: CoreHello) {
        if let secret = environment[Contract.Connection.developmentSecretVariable], !secret.isEmpty, !PeerCheck.selfIsTeamSigned() {
            return (.development, CoreHello(developmentSecret: secret))
        }
        return (.signed(requirement: CoreIdentity.requirement), CoreHello(launcherSecret: launcherSecret))
    }
}

/// Finding the core's socket and making sure the core is what serves it.
enum CoreConnector {
    /// Where the core's socket is for this person, by the core's own rule;
    /// `OFFLANE_CORE_SOCKET` names another (a test or development core),
    /// still checked the same way.
    static func socketPath(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> String {
        if let given = environment["OFFLANE_CORE_SOCKET"], !given.isEmpty { return given }
        do {
            return try CoreSocketPath.path(
                userData: CoreSocketPath.userData(home: NSHomeDirectory()),
                tmpdir: CoreSocketPath.tmpdir(environment: environment), uid: Int(getuid()))
        } catch {
            throw CoreConnection.ConnectFailure.failed("The core's socket has no path that fits.")
        }
    }

    /// Connects, then checks the process at the other end before anything
    /// is sent: the same user, and for a signed trust, code that meets the
    /// requirement. A squatter is refused and its socket closed unread.
    static func connect(path: String, trust: CoreTrust) throws -> SocketChannel {
        let socket: UnixSocket
        do {
            socket = try UnixSocket.connect(path: path)
        } catch let failure as UnixSocket.Failure where [ENOENT, ECONNREFUSED].contains(failure.code) {
            throw CoreConnection.ConnectFailure.nothingListening
        } catch {
            throw CoreConnection.ConnectFailure.failed("\(error)")
        }
        try vouch(for: socket, trust: trust)
        return SocketChannel(socket)
    }

    static func vouch(for socket: UnixSocket, trust: CoreTrust) throws {
        let token: audit_token_t
        let user: uid_t
        do {
            token = try socket.peerToken()
            user = try socket.peerUser()
        } catch {
            throw CoreConnection.ConnectFailure.failed("\(error)")
        }
        guard user == getuid() else {
            throw CoreConnection.ConnectFailure.refused("The core's socket is served by another user's process.")
        }
        guard case .signed(let requirement) = trust else { return }
        switch PeerCheck.check(token, requirement: requirement) {
        case .trusted: return
        case .refused(let status):
            throw CoreConnection.ConnectFailure.refused(
                "The core's socket is served by code that isn't Offlane's (\(PeerCheck.describe(token)); \(status)).")
        }
    }

    /// A connection that finds the socket each time it tries, as the core
    /// may have moved it (a new user name, a new temporary folder).
    static func connection(
        trust: CoreTrust, hello: CoreHello, path: (@Sendable () throws -> String)? = nil,
        startCore: CoreConnection.StartCore? = nil, options: CoreConnection.Options = .init()
    ) -> CoreConnection {
        let path = path ?? { try socketPath() }
        return CoreConnection(
            connect: {
                let channel: any ByteChannel = try connect(path: try path(), trust: trust)
                return channel
            },
            hello: hello, startCore: startCore, options: options)
    }
}

/// Starting the core when nothing answers at its socket: the program in the
/// Offlane.app the launcher ships inside, run with `--core`. Only code that
/// meets the core's requirement is started.
enum CoreStarter {
    /// The core's process, started; nil when it wasn't (and why is logged).
    static func start(launcher bundle: URL = Bundle.main.bundleURL, trust: CoreTrust) -> Result<Process, StartFailure> {
        guard let app = ContainingApp.offlaneApp(launcherBundle: bundle.path) else {
            return .failure(StartFailure("the launcher isn't inside Offlane.app"))
        }
        let program = ContainingApp.coreExecutable(offlaneApp: app)
        guard FileManager.default.isExecutableFile(atPath: program) else {
            return .failure(StartFailure("Offlane.app has no program to start it with"))
        }
        if case .signed(let requirement) = trust {
            guard PeerCheck.checkBundle(URL(fileURLWithPath: app), requirement: requirement) == .trusted else {
                return .failure(StartFailure("the Offlane.app around it isn't signed as Offlane"))
            }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = ContainingApp.coreArguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return .success(process)
        } catch {
            return .failure(StartFailure(error.localizedDescription))
        }
    }

    struct StartFailure: Error {
        let why: String
        init(_ why: String) { self.why = why }
    }
}
#endif
