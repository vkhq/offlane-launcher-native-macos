import Foundation

/// Where the core's socket is, worked out by the core's own rule
/// (offlane-core `src/transport/folder.ts`, `socketPath`): every client works
/// it out from the same inputs, so they all look in the same place.
///
/// `<userData>/run/core.sock` when that fits in the 103 bytes macOS has room
/// for (user names up to 46 bytes), otherwise
/// `<tmpdir>/offlane-<uid>/core.sock`, the person's own temporary folder.
public enum CoreSocketPath {
    /// The longest socket path, in bytes (104 less the terminating zero).
    public static let maxBytes = 103
    public static let socketName = "core.sock"
    /// The folder the core keeps its data in, under the person's home: where
    /// Electron's `userData` is for an app named Offlane.
    public static let dataFolder = "Library/Application Support/Offlane"

    public enum Failure: Error, Equatable, Sendable {
        /// Both places are too long for a socket.
        case tooLong
        /// A user id that is not a whole number of at least 0.
        case badUserId
    }

    /// The socket's path for these inputs, as the core works it out.
    public static func path(userData: String, tmpdir: String, uid: Int) throws(Failure) -> String {
        guard uid >= 0 else { throw .badUserId }
        let usual = PosixPath.join(userData, "run", socketName)
        if usual.utf8.count <= maxBytes { return usual }
        let fallback = PosixPath.join(tmpdir, "offlane-\(uid)", socketName)
        if fallback.utf8.count <= maxBytes { return fallback }
        throw .tooLong
    }

    /// The core's data folder for a person whose home is `home`.
    public static func userData(home: String) -> String {
        PosixPath.join(home, dataFolder)
    }

    /// The temporary folder a core started with this environment uses, as
    /// Node's `os.tmpdir()` finds it: `TMPDIR`, then `TMP`, then `TEMP`
    /// (the first that is set and not empty), else `/tmp`; one trailing slash
    /// dropped.
    public static func tmpdir(environment: [String: String]) -> String {
        var path = "/tmp"
        for key in ["TMPDIR", "TMP", "TEMP"] {
            if let value = environment[key], !value.isEmpty {
                path = value
                break
            }
        }
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}

/// POSIX paths joined and tidied as Node's `path.posix.join` and
/// `path.posix.normalize` do: empty parts skipped, separators collapsed,
/// `.` dropped and `..` taking the part before it (never above the root).
public enum PosixPath {
    public static func join(_ parts: String...) -> String {
        let joined = parts.filter { !$0.isEmpty }.joined(separator: "/")
        return joined.isEmpty ? "." : normalize(joined)
    }

    public static func normalize(_ path: String) -> String {
        guard !path.isEmpty else { return "." }
        let absolute = path.hasPrefix("/")
        let trailing = path.hasSuffix("/")
        var out: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..":
                if let last = out.last, last != ".." {
                    out.removeLast()
                } else if !absolute {
                    out.append(part)
                }
            default: out.append(part)
            }
        }
        var result = out.joined(separator: "/")
        if result.isEmpty {
            if absolute { return "/" }
            return trailing ? "./" : "."
        }
        if trailing { result += "/" }
        return absolute ? "/" + result : result
    }
}
