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
    /// A pipe written to on stop: the accepting thread sleeps until a
    /// connection or this, so a server with nobody connecting wakes nothing.
    private let wake: (read: Int32, write: Int32)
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
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else {
            let code = errno
            close(descriptor)
            throw Failure(call: "pipe", code: code)
        }
        wake = (ends[0], ends[1])
        let thread = Thread { [self] in acceptAll() }
        thread.name = "Offlane Launcher: fake core"
        thread.start()
    }

    deinit {
        stop()
        // Only now: stop() writes to it, and the thread holds the server
        // until it has stopped.
        close(wake.write)
    }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    /// Accepts until stopped, asleep between connections (a listener
    /// blocked in `accept` isn't reliably woken by closing it, so stopping
    /// writes to the wake pipe); then closes the listener.
    private func acceptAll() {
        defer {
            close(listener)
            close(wake.read)
        }
        while !isStopped {
            var ready = [
                pollfd(fd: listener, events: Int16(POLLIN), revents: 0),
                pollfd(fd: wake.read, events: Int16(POLLIN), revents: 0),
            ]
            guard poll(&ready, 2, -1) > 0, ready[0].revents & Int16(POLLIN) != 0 else { continue }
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
        var byte: UInt8 = 1
        _ = write(wake.write, &byte, 1)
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
