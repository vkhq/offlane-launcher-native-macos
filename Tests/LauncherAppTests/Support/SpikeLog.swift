#if canImport(AppKit)
import Foundation

/// What the spikes measured, appended to spikes.txt in the parity folder
/// (the Mac build's `parity` artifact), since tests run in parallel show
/// only failures' output.
@MainActor
enum SpikeLog {
    static func note(_ line: String) {
        print(line)
        let folder = Snapshot.outFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("spikes.txt")
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data((line + "\n").utf8))
    }
}
#endif
