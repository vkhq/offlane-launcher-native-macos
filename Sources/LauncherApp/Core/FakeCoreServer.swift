#if canImport(AppKit)
import Darwin
import Foundation
import LauncherKit

/// A fake core on a Unix socket, as the real core listens: each connection
/// accepted is served by the fake core. Stopping it closes every connection
/// and removes the socket, as a core that quits does.
final class FakeCoreServer: @unchecked Sendable {
    let path: String
    let core: FakeCore
    private let listener: Int32
    private let lock = NSLock()
    private var stopped = false

    struct Failure: Error, CustomStringConvertible {
        let call: String
        let code: Int32
        var description: String { "\(call): \(String(cString: strerror(code)))" }
    }

    /// Listens at `path` (a socket left there is replaced) and serves
    /// `core` on every connection.
    init(path: String, core: FakeCore) throws {
        self.path = path
        self.core = core
        unlink(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure(call: "socket", code: errno) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            close(descriptor)
            throw Failure(call: "bind", code: ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(descriptor, 8) == 0 else {
            let code = errno
            close(descriptor)
            throw Failure(call: "bind", code: code)
        }
        listener = descriptor
        let thread = Thread { [self] in acceptAll() }
        thread.name = "Offlane Launcher: fake core"
        thread.start()
    }

    deinit { stop() }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    /// Accepts until stopped, looking every 50 ms (a listener blocked in
    /// `accept` isn't reliably woken by closing it); then closes it.
    private func acceptAll() {
        defer { close(listener) }
        while !isStopped {
            var ready = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 50) > 0 else { continue }
            let accepted = accept(listener, nil, nil)
            if accepted < 0 { continue }
            if isStopped {
                close(accepted)
                return
            }
            let channel = SocketChannel(UnixSocket.adopting(accepted))
            let core = core
            Task { await core.serve(channel) }
        }
    }

    /// Stops listening, closes every connection and removes the socket.
    func stop() {
        lock.lock()
        let was = stopped
        stopped = true
        lock.unlock()
        guard !was else { return }
        unlink(path)
        let core = core
        Task { await core.dropAll() }
    }

    /// Stops and waits until every connection is closed.
    func stopAndWait() async {
        stop()
        await core.dropAll()
    }

    /// A short socket path of its own in the temporary folder.
    static func temporaryPath() -> String {
        "/tmp/ofl-\(UUID().uuidString.prefix(8)).sock"
    }
}
#endif
