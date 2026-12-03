#if canImport(AppKit)
import Darwin

/// A Unix stream socket connected to the other end, and what the kernel
/// says about the process there. Its descriptor never changes, and is
/// closed when the last holder lets it go.
final class UnixSocket: @unchecked Sendable {
    let descriptor: Int32

    struct Failure: Error, CustomStringConvertible, Equatable {
        let call: String
        let code: Int32
        var description: String { "\(call): \(String(cString: strerror(code)))" }
    }

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    /// A socket a listener accepted; it is closed with this.
    static func adopting(_ descriptor: Int32) -> UnixSocket {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return UnixSocket(descriptor: descriptor)
    }

    deinit { close(descriptor) }

    /// Connects to the socket at `path`.
    static func connect(path: String) throws -> UnixSocket {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw Failure(call: "connect", code: ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure(call: "socket", code: errno) }
        let socket = UnixSocket(descriptor: descriptor)
        // A closed server is an error from write, not a signal that ends the app.
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { throw Failure(call: "connect", code: errno) }
        return socket
    }

    /// The server's audit token, as the kernel recorded it: who is really
    /// at the other end, to check its code signature before anything is sent.
    func peerToken() throws -> audit_token_t {
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0 else {
            throw Failure(call: "LOCAL_PEERTOKEN", code: errno)
        }
        return token
    }

    /// The user the process at the other end runs as.
    func peerUser() throws -> uid_t {
        var user: uid_t = 0
        var group: gid_t = 0
        guard getpeereid(descriptor, &user, &group) == 0 else { throw Failure(call: "getpeereid", code: errno) }
        return user
    }

    /// The server's process id.
    func peerProcess() throws -> pid_t {
        var pid: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0 else {
            throw Failure(call: "LOCAL_PEERPID", code: errno)
        }
        return pid
    }
}
#endif
