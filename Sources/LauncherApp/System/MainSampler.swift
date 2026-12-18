#if canImport(AppKit) && arch(arm64)
import Darwin
import Foundation

/// For finding where the main thread's time goes, only when
/// `OFFLANE_PROFILE` names a file: every millisecond, if the main thread is
/// running, it is stopped for a moment and its stack read (its frame
/// pointers), then let go. Every few seconds the file gets the functions
/// the samples were in (inclusive and at the top), with their counts, for
/// the bench to keep. SIGUSR1 starts the counts again; SIGUSR2 writes
/// them at once to the file's name with the next number added (a phase of
/// the bench's own); SIGWINCH stops sampling and SIGURG starts it again,
/// so a phase can count only its moments (a key to its rows). Nothing runs
/// unless asked.
final class MainSampler: @unchecked Sendable {
    private let path: String
    private let port: thread_act_t
    private let low: UInt
    private let high: UInt
    /// Frames read while the main thread is stopped go here: nothing may
    /// allocate then (it could hold the allocator's lock).
    private let frames = UnsafeMutablePointer<UInt>.allocate(capacity: MainSampler.depth)
    private static let depth = 160
    private var inclusive: [UInt: Int] = [:]
    private var top: [UInt: Int] = [:]
    private var looked = 0
    private var running = 0
    private let lock = NSLock()
    private var phase = 0
    private var paused = false
    private var signals: [DispatchSourceSignal] = []

    /// Starts it, from the main thread, when asked for.
    @MainActor
    static func startIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["OFFLANE_PROFILE"], !path.isEmpty else { return }
        let sampler = MainSampler(path: path)
        sampler.listen()
        let thread = Thread { sampler.run() }
        thread.name = "Offlane Launcher: main sampler"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    @MainActor
    private init(path: String) {
        self.path = path
        port = mach_thread_self()
        let me = pthread_self()
        high = UInt(bitPattern: pthread_get_stackaddr_np(me))
        low = high - UInt(pthread_get_stacksize_np(me))
    }

    private func listen() {
        let queue = DispatchQueue(label: "Offlane Launcher: main sampler signals")
        signal(SIGUSR1, SIG_IGN)
        signal(SIGUSR2, SIG_IGN)
        signal(SIGWINCH, SIG_IGN)
        signal(SIGURG, SIG_IGN)
        let starts = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: queue)
        starts.setEventHandler { [self] in reset() }
        starts.resume()
        let writes = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: queue)
        writes.setEventHandler { [self] in writePhase() }
        writes.resume()
        let pauses = DispatchSource.makeSignalSource(signal: SIGWINCH, queue: queue)
        pauses.setEventHandler { [self] in lock.withLock { paused = true } }
        pauses.resume()
        let resumes = DispatchSource.makeSignalSource(signal: SIGURG, queue: queue)
        resumes.setEventHandler { [self] in lock.withLock { paused = false } }
        resumes.resume()
        signals = [starts, writes, pauses, resumes]
    }

    private func reset() {
        lock.withLock {
            inclusive.removeAll()
            top.removeAll()
            looked = 0
            running = 0
        }
    }

    private func writePhase() {
        let number = lock.withLock { () -> Int in
            phase += 1
            return phase
        }
        write(to: "\(path).\(number)")
    }

    private func run() {
        var lastWrite = Date()
        while true {
            usleep(1000)
            lock.withLock { if !paused { sampleOnce() } }
            if Date().timeIntervalSince(lastWrite) > 5 {
                lastWrite = Date()
                write(to: path)
            }
        }
    }

    private func isRunning() -> Bool {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS && info.run_state == TH_STATE_RUNNING
    }

    private static func strip(_ address: UInt64) -> UInt {
        UInt(address & 0x0000_7FFF_FFFF_FFFF)
    }

    private func sampleOnce() {
        looked += 1
        guard isRunning(), thread_suspend(port) == KERN_SUCCESS else { return }
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let got = withUnsafeMutablePointer(to: &state) { pointer in
            pointer.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                thread_get_state(port, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count)
            }
        }
        var n = 0
        if got == KERN_SUCCESS {
            frames[0] = Self.strip(state.__pc)
            frames[1] = Self.strip(state.__lr)
            n = 2
            var fp = UInt(Self.strip(state.__fp))
            while n < Self.depth, fp >= low, fp + 16 <= high, fp & 7 == 0 {
                guard let pointer = UnsafePointer<UInt>(bitPattern: fp) else { break }
                let next = pointer[0]
                frames[n] = Self.strip(UInt64(pointer[1]))
                n += 1
                guard next > fp else { break }
                fp = next
            }
        }
        thread_resume(port)
        guard n > 0 else { return }
        running += 1
        top[frames[0], default: 0] += 1
        var seen = Set<UInt>()
        for index in 0..<n where seen.insert(frames[index]).inserted {
            inclusive[frames[index], default: 0] += 1
        }
    }

    /// The symbol an address is in, and its image's name.
    private static func symbol(_ address: UInt, returnAddress: Bool) -> String {
        var info = Dl_info()
        let lookup = returnAddress && address > 0 ? address - 1 : address
        guard let raw = UnsafeRawPointer(bitPattern: lookup), dladdr(raw, &info) != 0 else {
            return String(format: "0x%lx", address)
        }
        let name = info.dli_sname.map { String(cString: $0) } ?? String(format: "0x%lx", address)
        let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
        return "\(name)  [\(image)]"
    }

    private func write(to file: String) {
        let (inclusive, top, looked, running) = lock.withLock { (self.inclusive, self.top, self.looked, self.running) }
        // By symbol, adding the addresses in it.
        var bySymbol: [String: Int] = [:]
        for (address, count) in inclusive {
            bySymbol[Self.symbol(address, returnAddress: true), default: 0] += count
        }
        var topBySymbol: [String: Int] = [:]
        for (address, count) in top {
            topBySymbol[Self.symbol(address, returnAddress: false), default: 0] += count
        }
        var lines = ["looked \(looked) times, main thread running in \(running)", "", "inclusive:"]
        for (name, count) in bySymbol.sorted(by: { $0.value > $1.value }).prefix(400) {
            lines.append("\(count)\t\(name)")
        }
        lines.append("")
        lines.append("at the top:")
        for (name, count) in topBySymbol.sorted(by: { $0.value > $1.value }).prefix(80) {
            lines.append("\(count)\t\(name)")
        }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: file, atomically: true, encoding: .utf8)
    }
}
#endif
