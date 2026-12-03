#if canImport(AppKit)
import Foundation
import XCTest

/// Another process for a test to talk to: a hotkey holder, a socket server.
/// It is started, its first line read, and it ends when the test lets go.
final class ChildProcess {
    let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()

    init(_ executable: String, _ arguments: [String]) throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
    }

    var pid: pid_t { process.processIdentifier }

    /// The next line it prints, waiting at most `timeout` seconds.
    func line(timeout: TimeInterval = 120) throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        let handle = output.fileHandleForReading
        while Date() < deadline {
            if let end = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[..<end], as: UTF8.self)
                buffer.removeSubrange(...end)
                return line
            }
            // Read only what is there, so a silent child can't hang the test.
            var ready = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 100) > 0 else { continue }
            let chunk = handle.availableData
            if chunk.isEmpty { break }  // it closed its output
            buffer.append(chunk)
        }
        throw Failure(message: "\(process.executableURL?.lastPathComponent ?? "child") printed no line")
    }

    struct Failure: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    /// Closes its input and ends it.
    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }

    deinit { stop() }

    /// A Swift file compiled to an executable (signed ad hoc by the linker,
    /// as every arm64 binary is) in a fresh temporary folder.
    static func compileSwift(_ source: String, name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("launcher-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name).swift")
        try source.write(to: file, atomically: true, encoding: .utf8)
        let binary = folder.appendingPathComponent(name)
        let swiftc = Process()
        swiftc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        swiftc.arguments = ["swiftc", "-O", "-o", binary.path, file.path]
        try swiftc.run()
        swiftc.waitUntilExit()
        XCTAssertEqual(swiftc.terminationStatus, 0, "swiftc \(name)")
        return binary
    }
}
#endif
