// The launcher's bench on a Mac: the built app (release) against the core's
// launcher test server, driven as a person drives it, with keys posted to
// the session as a keyboard sends them, and measured as Activity Monitor
// measures it. Compiled and run by scripts/perf/run.sh:
//   bench <launcher pid> <core pid> <out.json>
// It reads the launcher's trace lines (OFFLANE_TRACE=launcher) from the
// unified log, and each process's memory, CPU time and wakeups from
// proc_pid_rusage. Nothing here decides a budget: scripts/perf-gate.mjs
// does, from what this writes.
import AppKit
import CoreGraphics
import Darwin
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
guard args.count >= 4, let launcher = Int32(args[1]), let core = Int32(args[2]) else {
    FileHandle.standardError.write(Data("bench <launcher pid> <core pid> <out.json> [quick|full] [sample-show.txt]\n".utf8))
    exit(2)
}
let outPath = args[3]
let quick = args.count > 4 && args[4] == "quick"

func say(_ text: String) { print("bench: \(text)") }

// MARK: Time

func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }
func sleepMs(_ ms: Double) { if ms > 0 { usleep(useconds_t(ms * 1000)) } }

// MARK: Usage (Activity Monitor's Memory, CPU time and Idle Wake Ups)

struct Usage {
    var footprint: Double  // MB
    var cpu: Double  // s
    var idleWakeups: Double
    var wakeups: Double  // idle and interrupt
}

let timebase: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer) / Double(info.denom)
}()

/// Each thread's CPU time (user and system, seconds) by its handle, with
/// its name: where a process's CPU goes.
func threadTimes(_ pid: Int32) -> [UInt64: (name: String, cpu: Double, system: Double)] {
    var handles = [UInt64](repeating: 0, count: 512)
    let bytes = handles.withUnsafeMutableBytes {
        proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, $0.baseAddress, Int32($0.count))
    }
    guard bytes > 0 else { return [:] }
    var out: [UInt64: (name: String, cpu: Double, system: Double)] = [:]
    for handle in handles.prefix(Int(bytes) / 8) {
        var info = proc_threadinfo()
        let got = proc_pidinfo(pid, PROC_PIDTHREADINFO, handle, &info, Int32(MemoryLayout<proc_threadinfo>.size))
        guard got == Int32(MemoryLayout<proc_threadinfo>.size) else { continue }
        let name = withUnsafeBytes(of: info.pth_name) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let nanoseconds: UInt64 = info.pth_user_time + info.pth_system_time
        out[handle] = (name: name, cpu: Double(nanoseconds) / 1e9, system: Double(info.pth_system_time) / 1e9)
    }
    return out
}

/// What each thread spent between two looks, biggest first.
func threadSpend(_ before: [UInt64: (name: String, cpu: Double, system: Double)], _ after: [UInt64: (name: String, cpu: Double, system: Double)]) -> [[String: Any]] {
    var spent: [(name: String, cpu: Double, system: Double)] = []
    for (handle, now) in after {
        let name: String = now.name.isEmpty ? "thread \(handle)" : now.name
        let earlier: Double = before[handle]?.cpu ?? 0
        let earlierSystem: Double = before[handle]?.system ?? 0
        let cpu: Double = now.cpu - earlier
        if cpu >= 0.01 { spent.append((name: name, cpu: cpu, system: now.system - earlierSystem)) }
    }
    spent.sort { $0.cpu > $1.cpu }
    var out: [[String: Any]] = []
    for thread in spent.prefix(12) {
        let rounded: Double = (thread.cpu * 1000).rounded() / 1000
        let system: Double = (thread.system * 1000).rounded() / 1000
        out.append(["thread": thread.name, "cpuSeconds": rounded, "systemSeconds": system])
    }
    return out
}

func usage(_ pid: Int32) -> Usage? {
    var info = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard ok == 0 else { return nil }
    let ticks = Double(info.ri_user_time + info.ri_system_time)
    return Usage(
        footprint: Double(info.ri_phys_footprint) / 1_048_576,
        cpu: ticks * timebase / 1e9,
        idleWakeups: Double(info.ri_pkg_idle_wkups),
        wakeups: Double(info.ri_pkg_idle_wkups + info.ri_interrupt_wkups))
}

func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

/// CPU % and wakeups a second over `seconds`, at rest.
func atRest(_ pid: Int32, seconds: Double) -> [String: Double] {
    guard let a = usage(pid) else { return [:] }
    sleepMs(seconds * 1000)
    guard let b = usage(pid) else { return [:] }
    return [
        "cpuPercent": (b.cpu - a.cpu) / seconds * 100,
        "idleWakeupsPerSecond": (b.idleWakeups - a.idleWakeups) / seconds,
        "wakeupsPerSecond": (b.wakeups - a.wakeups) / seconds,
        "memoryMB": b.footprint,
    ]
}

// MARK: The trace, from the unified log

/// The launcher's trace lines since `start`, read once the rounds are done
/// (`log stream` into a pipe holds its lines back until its buffer fills).
func traceLines(since start: Date) -> [[String: Any]] {
    let format = DateFormatter()
    format.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
    process.arguments = [
        "show", "--style", "ndjson", "--info", "--start", format.string(from: start.addingTimeInterval(-2)),
        "--predicate", #"subsystem == "app.offlane.launcher" AND category == "trace""#,
    ]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    var lines: [[String: Any]] = []
    for line in data.split(separator: 0x0A) {
        guard let event = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
              let message = event["eventMessage"] as? String,
              let at = message.range(of: "launcher-trace "),
              let object = try? JSONSerialization.jsonObject(with: Data(message[at.upperBound...].utf8)) as? [String: Any]
        else { continue }
        lines.append(object)
    }
    return lines
}

/// A round of typing: what was typed, and when (epoch ms), so its trace
/// lines are those whose key went down in it.
struct Round {
    let kind: String
    let word: String
    let start: Double
    let end: Double
}
var rounds: [Round] = []

func round(_ kind: String, _ word: String, _ typing: () -> Void) {
    let start = nowMs()
    typing()
    rounds.append(Round(kind: kind, word: word, start: start - 1, end: nowMs()))
}

/// A query line's laid-out ms, from the key.
func laidOut(_ line: [String: Any]) -> Double? {
    guard line["what"] == nil, let ms = line["ms"] as? [String: Double] else { return nil }
    return ms["laidOut"]
}

// MARK: Keys, posted to the session as a keyboard sends them

let keyCodes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
    "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
    "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37,
    "j": 38, "k": 40, "n": 45, "m": 46, ".": 47, " ": 49, "+": 24,
]
let source = CGEventSource(stateID: .hidSystemState)

/// A key down and up: to the session (the hotkey, which the window server
/// takes), or to the launcher's process (typing: its panel has the keys
/// without its app being frontmost, and keys sent to the session go to the
/// frontmost app).
func post(_ code: CGKeyCode, flags: CGEventFlags = [], text: String? = nil, toLauncher: Bool = true) {
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
        event.flags = flags
        if let text {
            let units = Array(text.utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        if toLauncher { event.postToPid(launcher) } else { event.post(tap: .cghidEventTap) }
    }
}

/// Types `text`, a key every `apart` ms, each on its own time (not after
/// the last one's posting, so the gaps don't stretch).
func type(_ text: String, apart: Double) {
    let start = nowMs()
    for (index, character) in text.enumerated() {
        let due = start + Double(index) * apart
        sleepMs(due - nowMs())
        let lower = Character(character.lowercased())
        post(keyCodes[lower] ?? 49, flags: character == "+" ? .maskShift : [], text: String(character))
    }
}

func escape() { post(53) }
func hotkey() { post(49, flags: .maskAlternate, toLauncher: false) }

/// Whether the launcher's panel is on screen (a window of its, wider than
/// the menu bar's icon).
func panelShown() -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
        return false
    }
    return list.contains { window in
        guard (window[kCGWindowOwnerPID as String] as? Int32) == launcher,
              let bounds = window[kCGWindowBounds as String] as? [String: Double]
        else { return false }
        return (bounds["Width"] ?? 0) > 300
    }
}

func waitFor(_ ms: Double, _ done: () -> Bool) -> Bool {
    let end = nowMs() + ms
    while nowMs() < end {
        if done() { return true }
        sleepMs(10)
    }
    return done()
}

var shows = 0
var showsFailed = 0
var showsAlreadyUp = 0

/// The frontmost app, as the workspace says.
func frontmost() -> String {
    guard let app = NSWorkspace.shared.frontmostApplication else { return "none" }
    return "\(app.bundleIdentifier ?? app.localizedName ?? "?") (\(app.processIdentifier))\(app.processIdentifier == launcher ? ", the launcher" : "")"
}

/// The launcher's windows on screen, as the window server lists them.
func launcherWindows() -> [String] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { window in
        guard (window[kCGWindowOwnerPID as String] as? Int32) == launcher else { return nil }
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        let layer = window[kCGWindowLayer as String] as? Int ?? 0
        let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
        return "\(Int(bounds["X"] ?? 0)),\(Int(bounds["Y"] ?? 0)) \(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0)) layer \(layer) alpha \(alpha)"
    }
}

@discardableResult
func show() -> Bool {
    shows += 1
    if panelShown() {
        showsAlreadyUp += 1
        return true
    }
    hotkey()
    if waitFor(2000, panelShown) { return true }
    showsFailed += 1
    return false
}

func hide() {
    for _ in 0..<3 where panelShown() {
        escape()
        _ = waitFor(300) { !panelShown() }
    }
    if panelShown() {
        hotkey()
        _ = waitFor(1000) { !panelShown() }
    }
}

/// The launcher's memory by region (vmmap) and by kind of object (heap),
/// next to the results, for reading.
func memoryDump(_ when: String) {
    guard args.count > 5 else { return }
    let folder = URL(fileURLWithPath: args[5]).deletingLastPathComponent()
    for (tool, arguments, name) in [
        ("/usr/bin/vmmap", ["--summary", String(launcher)], "vmmap-\(when).txt"),
        ("/usr/bin/heap", ["-sortBySize", String(launcher)], "heap-\(when).txt"),
    ] {
        let run = Process()
        run.executableURL = URL(fileURLWithPath: tool)
        run.arguments = arguments
        let file = folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: file.path, contents: nil)
        run.standardOutput = try? FileHandle(forWritingTo: file)
        run.standardError = FileHandle.nullDevice
        try? run.run()
        run.waitUntilExit()
    }
}

// MARK: The run

let began = Date()
var results: [String: Any] = ["quick": quick]
var notes: [String] = []

func median(_ values: [Double]) -> Double? {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return nil }
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

func write() {
    results["notes"] = notes
    if let data = try? JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys]) {
        FileManager.default.createFile(atPath: outPath, contents: data)
    }
}

let restSeconds: Double = quick ? 15 : 60

notes.append("windows at the start: \(launcherWindows())")

// 1. At rest, never shown (the launcher started and connected, settled).
say("at rest, never shown")
results["restNeverShown"] = atRest(launcher, seconds: restSeconds)
results["restNeverShownCore"] = atRest(core, seconds: 1)
write()

// 2. One show: memory 5 s and 60 s after, CPU and wakeups at rest after it.
say("one show")
guard show() else {
    notes.append("the panel didn't show for the posted hotkey: nothing else measured")
    write()
    exit(3)
}
notes.append("windows shown: \(launcherWindows())")
notes.append("frontmost as shown: \(frontmost())")
// Do typed keys reach the panel? A word typed, the screen kept, then
// again with the launcher made the frontmost app.
func shot(_ name: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", (outPath as NSString).deletingLastPathComponent + "/\(name).png"]
    try? process.run()
    process.waitUntilExit()
}
let probeStart = nowMs()
type("probe", apart: 30)
sleepMs(500)
shot("typed-to-process")
for (index, how) in ["to the session"].enumerated() {
    _ = index
    for character in "xy" { post(keyCodes[character]!, text: String(character), toLauncher: false) }
    sleepMs(500)
    shot("typed-\(how.replacingOccurrences(of: " ", with: "-"))")
}
let activated = NSRunningApplication(processIdentifier: launcher)?.activate() ?? false
sleepMs(300)
notes.append("activate asked: \(activated); frontmost then: \(frontmost())")
type("zz", apart: 30)
sleepMs(500)
shot("typed-after-activate")
let probeLines = traceLines(since: Date(timeIntervalSince1970: probeStart / 1000))
notes.append("probe trace lines: \(probeLines.map { "\($0["q"] ?? "?")" })")
sleepMs(1000)
hide()
notes.append("windows hidden: \(launcherWindows())")
sleepMs(5000)
var afterShow: [String: Double] = ["memoryMB5s": usage(launcher)?.footprint ?? -1]
let restAfter = atRest(launcher, seconds: max(restSeconds, 55))
afterShow["memoryMB60s"] = usage(launcher)?.footprint ?? -1
memoryDump("after-show")
for (key, value) in restAfter where key != "memoryMB" { afterShow[key] = value }
results["afterOneShow"] = afterShow
write()

// 3. The first letter from the empty query's suggestions, 80 ms a key.
say("first letter")
let rounds_ = quick ? 4 : 10
// From the suggestions shown and settled; and typed at once after the
// hotkey (50 ms after the panel is on screen), as people type.
for (settle, tag) in [(700.0, ""), (50.0, " at once")] {
    for word in ["safari", "zoom"] {
        for _ in 0..<rounds_ {
            show()
            sleepMs(settle)
            round("first\(tag)", word) { type(word, apart: 80) }
            sleepMs(600)
            hide()
            sleepMs(300)
        }
    }
}

// 4. Bursts: the last key, keys 5 ms and 80 ms apart; and the same last key
// typed after a pause (a single key).
say("bursts")
for word in ["safari", "weather tokyo"] {
    for apart in [5.0, 80.0] {
        for _ in 0..<rounds_ {
            show()
            sleepMs(700)
            round("burst \(Int(apart)) ms", word) { type(word, apart: apart) }
            sleepMs(1000)
            hide()
            sleepMs(300)
        }
    }
    for _ in 0..<rounds_ {
        show()
        sleepMs(700)
        type(String(word.dropLast()), apart: 80)
        sleepMs(700)
        round("single key", word) { type(String(word.last!), apart: 0) }
        sleepMs(700)
        hide()
        sleepMs(300)
    }
}

// 5. A long query, 80 ms a key: every key's laid-out ms.
say("long query")
for _ in 0..<(quick ? 2 : 5) {
    show()
    sleepMs(700)
    round("long", "convert video to gif") { type("convert video to gif", apart: 80) }
    sleepMs(800)
    hide()
    sleepMs(300)
}

// 5b. Where the launcher's CPU goes while it is used: per show (no key),
// per second shown with nothing typed, per key; for reading, not judged.
say("cpu split")
// With the launcher's own sampler on (BENCH_PROFILE), each part is
// profiled alone: SIGUSR1 starts its counts again, SIGUSR2 writes them
// (profile.txt.1, .2, …).
let profiling = ProcessInfo.processInfo.environment["BENCH_PROFILE"] == "1"
func spent(_ body: () -> Void) -> Double {
    if profiling { kill(launcher, SIGUSR1) }
    let before = usage(launcher)?.cpu ?? 0
    body()
    let cpu = (usage(launcher)?.cpu ?? 0) - before
    if profiling { kill(launcher, SIGUSR2) }
    return cpu
}
var split: [String: Double] = [:]
split["tenShowsNoKeys"] = spent {
    for _ in 0..<10 {
        show()
        sleepMs(300)
        hide()
        sleepMs(300)
    }
}
split["shownFiveSecondsNoKeys"] = spent {
    show()
    sleepMs(5000)
    hide()
    sleepMs(300)
}
split["shownFiveSecondsAfterSafari"] = spent {
    show()
    type("safari", apart: 80)
    sleepMs(5000)
    hide()
    sleepMs(300)
}
split["fiveSafarisTyped"] = spent {
    for _ in 0..<5 {
        show()
        sleepMs(300)
        type("safari", apart: 80)
        sleepMs(500)
        hide()
        sleepMs(300)
    }
}
results["cpuSplit"] = split

// 5c. With the sampler on: where the main thread's time goes from a key to
// its rows, only then (the sampler paused otherwise), for a first letter
// from the suggestions, a later letter, and a key that takes a row away
// (profile.txt.5 on): for reading, not judged.
if profiling {
    say("letters profiled")
    func profiled(_ before: String, _ key: String) {
        kill(launcher, SIGUSR1)
        kill(launcher, SIGWINCH)
        for _ in 0..<(quick ? 12 : 20) {
            show()
            sleepMs(700)
            if !before.isEmpty {
                type(before, apart: 80)
                sleepMs(80)
            }
            kill(launcher, SIGURG)
            type(key, apart: 0)
            sleepMs(150)
            kill(launcher, SIGWINCH)
            sleepMs(300)
            hide()
            sleepMs(300)
        }
        kill(launcher, SIGUSR2)
        kill(launcher, SIGURG)
    }
    profiled("", "s")
    profiled("sa", "f")
    profiled("", "z")
    profiled("safar", "i")
}

// 6. CPU while typing 20 queries (80 ms a key), the launcher's and the
// core's; then memory after 50 queries.
say("typing")
let queries = [
    "safari", "zoom", "notes", "calendar", "weather tokyo", "convert video to gif", "terminal", "mail",
    "music", "photos", "settings", "clipboard", "finder", "preview", "messages", "maps", "reminders",
    "calculator", "timer 5 min", "2+2",
]
let beforeL = usage(launcher), beforeC = usage(core)
let threadsBefore = threadTimes(launcher)
for query in queries {
    show()
    sleepMs(300)
    type(query, apart: 80)
    sleepMs(500)
    hide()
    sleepMs(200)
}
if let beforeL, let beforeC, let afterL = usage(launcher), let afterC = usage(core) {
    results["typing20"] = [
        "launcherWakeups": afterL.wakeups - beforeL.wakeups,
        "launcherCpuSeconds": afterL.cpu - beforeL.cpu,
        "coreCpuSeconds": afterC.cpu - beforeC.cpu,
    ]
}
results["typing20Threads"] = threadSpend(threadsBefore, threadTimes(launcher))
for query in queries + queries.prefix(10) {
    show()
    sleepMs(200)
    type(query, apart: 30)
    sleepMs(300)
    hide()
    sleepMs(150)
}
sleepMs(5000)
results["after50Queries"] = ["memoryMB": usage(launcher)?.footprint ?? -1]
// What the memory is, for reading.
memoryDump("after-use")
results["restAfterUse"] = atRest(launcher, seconds: restSeconds)
write()

// 7. Where the main thread's time goes as the panel shows and a word is
// typed at once (`sample`, every ms, beside the shows): for reading, not
// judged.
if args.count > 5 {
    say("profile")
    let sampler = Process()
    sampler.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    sampler.arguments = [String(launcher), "8", "1", "-mayDie", "-file", args[5]]
    sampler.standardOutput = FileHandle.nullDevice
    sampler.standardError = FileHandle.nullDevice
    try? sampler.run()
    sleepMs(500)
    let end = nowMs() + 7000
    while nowMs() < end {
        show()
        sleepMs(50)
        type("safari", apart: 5)
        sleepMs(500)
        hide()
        sleepMs(200)
    }
    sampler.waitUntilExit()
}

// The rounds' trace lines: each line belongs to the round its key went
// down in.
let lines = traceLines(since: began)
var firstLetter: [String: [Double]] = [:]
// Each first-letter sample's trace id, in the same order, so the gate can
// put the core's own line for it beside it (core-trace.txt).
var firstLetterIds: [String: [String]] = [:]
var bursts: [String: [Double]] = [:]
var long: [Double] = []
for round in rounds {
    let mine = lines.filter { line in
        guard let at = line["at"] as? Double, laidOut(line) != nil else { return false }
        return at >= round.start && at <= round.end + 1
    }
    switch round.kind {
    case "first", "first at once":
        let tag = round.kind == "first" ? "" : " at once"
        for line in mine {
            guard let q = line["q"] as? String, round.word.hasPrefix(q), let ms = laidOut(line) else { continue }
            let key = q.count == 1 ? "first" : q.count == 2 ? "second" : "third on"
            firstLetter["\(round.word):\(key)\(tag)", default: []].append(ms)
            firstLetterIds["\(round.word):\(key)\(tag)", default: []].append(line["id"] as? String ?? "")
        }
    case "long":
        long += mine.compactMap(laidOut)
    default:
        if let last = mine.last(where: { ($0["q"] as? String) == round.word }), let ms = laidOut(last) {
            let kind = round.kind.replacingOccurrences(of: "burst ", with: "")
            bursts["\(round.word) \(kind)", default: []].append(ms)
        }
    }
}
results["firstLetter"] = firstLetter
results["firstLetterIds"] = firstLetterIds
results["bursts"] = bursts
results["longQuery"] = long
results["alive"] = alive(launcher)
results["shows"] = ["asked": shows, "failed": showsFailed, "alreadyUp": showsAlreadyUp]
results["traceLines"] = lines.count
if let data = try? JSONSerialization.data(withJSONObject: lines, options: [.sortedKeys]) {
    FileManager.default.createFile(atPath: (outPath as NSString).deletingLastPathComponent + "/trace.json", contents: data)
}
results["rounds"] = rounds.count
write()
say("done")
