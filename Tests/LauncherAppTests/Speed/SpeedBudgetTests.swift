#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The speed budgets, measured through a fake core over a real Unix socket
/// as the app is joined to it: the launcher's hotkey to the panel drawn,
/// a keystroke to the core's first rows drawn, and scrolling 500 rows.
/// (Idle memory and CPU are the built app's, measured by
/// `scripts/idle-budget.sh` in the Mac build.) What each measured is
/// written to `budgets.txt` in the snapshots artifact. They run on their
/// own, one at a time, in the Mac build's Speed budgets step
/// (`SPEED_BUDGETS=1`), not among the parallel tests, whose load would
/// measure the runner.
extension PanelCoreTests {
    func budgetsOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SPEED_BUDGETS"] == "1", "speed budgets run on their own")
    }

    /// Milliseconds since `start`.
    static func ms(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    }

    /// The panel's views brought up to date and drawn, as the next frame
    /// would draw them.
    func drawNow() {
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        controller.panel.displayIfNeeded()
    }

    /// Milliseconds from `start` until `done` holds and the panel is drawn,
    /// the main actor yielding meanwhile so the socket's answers come in;
    /// nil past `limit`.
    func millis(from start: ContinuousClock.Instant, until done: () -> Bool, limit: Double = 2000) async -> Double? {
        while !done() {
            if Self.ms(since: start) > limit { return nil }
            await Task.yield()
        }
        drawNow()
        return Self.ms(since: start)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return .infinity }
        let at = Int((Double(sorted.count - 1) * p).rounded())
        return sorted[at]
    }

    static func say(_ values: [Double]) -> String {
        String(format: "median %.2f ms, 90th %.2f ms, max %.2f ms over %d",
               percentile(values, 0.5), percentile(values, 0.9), values.max() ?? 0, values.count)
    }

    /// Appends a line to budgets.txt in the snapshots folder.
    static func record(_ line: String) {
        print(line)
        let folder = Snapshot.outFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("budgets.txt")
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data((line + "\n").utf8))
    }

    /// The launcher's hotkey to the panel up, with the keys, and drawn:
    /// under 30 ms at the median.
    func testBudgetHotkeyToVisible() async throws {
        try budgetsOnly()
        let mac = TestHotkeys()
        _ = try await startHub(Self.hubScenario, mac)
        try await eventually("held") { mac.holds("Alt+Space") }
        var times: [Double] = []
        for _ in 0..<15 {
            let start = ContinuousClock.now
            mac.press("Alt+Space")
            let shown = await millis(from: start) { self.controller.panel.isVisible }
            times.append(try XCTUnwrap(shown, "the panel didn't come up"))
            mac.press("Alt+Space")
            try await eventually("hidden") { !self.controller.panel.isVisible }
            try await Task.sleep(for: .milliseconds(50))
        }
        Self.record("hotkey to visible: \(Self.say(times)) (budget: under 30 ms)")
        XCTAssertLessThan(Self.percentile(times, 0.5), 30, "hotkey to visible over budget: \(Self.say(times))")
    }

    /// The launcher's hotkey to the panel's first row drawn, through the
    /// fake core over the socket: the first show after connecting, and
    /// later shows (each after a show and a hide). Also counted: shows
    /// whose rows were there as the panel came up, before any answer.
    func testBudgetHotkeyToFirstRow() async throws {
        try budgetsOnly()
        var scenario = Self.hubScenario
        scenario.shown = .init(search: .init(sections: [
            ResultSection(heading: "Suggestions", items: (1...8).map { Self.row("Row \($0)") }),
        ]))
        var firsts: [Double] = []
        var laters: [Double] = []
        var inFirstFrame = 0
        for _ in 0..<6 {
            let mac = TestHotkeys()
            _ = try await startHub(scenario, mac)
            try await eventually("held") { mac.holds("Alt+Space") }
            for show in 0..<4 {
                let start = ContinuousClock.now
                mac.press("Alt+Space")
                if show > 0, controller.panel.isVisible, !titles.isEmpty { inFirstFrame += 1 }
                let drawn = await millis(from: start) { self.controller.panel.isVisible && !self.titles.isEmpty }
                let time = try XCTUnwrap(drawn, "no first row")
                if show == 0 { firsts.append(time) } else { laters.append(time) }
                mac.press("Alt+Space")
                try await eventually("hidden") { !self.controller.panel.isVisible }
                try await Task.sleep(for: .milliseconds(50))
            }
            controller.hide()
            await link.stop()
            server?.stop()
            server = nil
        }
        Self.record("hotkey to first row, first show: \(Self.say(firsts)) (budget: hotkey to visible plus one round trip)")
        Self.record("hotkey to first row, later shows: \(Self.say(laters)); \(inFirstFrame) of \(laters.count) with rows as the panel came up (budget: all, under 30 ms)")
        XCTAssertEqual(inFirstFrame, laters.count, "a later show came up without its rows")
        XCTAssertLessThan(Self.percentile(laters, 0.5), 30, "hotkey to first row over budget: \(Self.say(laters))")
    }

    /// A keystroke in the field to the core's first rows for it drawn, over
    /// the socket: under 12 ms at the median.
    func testBudgetKeystrokeToFirstChunk() async throws {
        try budgetsOnly()
        let typed = Array("abcdefghijklmnopqrstuvwxyzabcd")
        var searches: [String: SearchAnswer] = [:]
        for end in 1...typed.count {
            let text = String(typed[0..<end])
            searches[text] = .init(sections: [ResultSection(heading: "Found", items: [Self.row("row \(text)"), Self.row("more \(text)")])])
        }
        _ = try await start(FakeScenario(name: "keystrokes", searches: searches))
        controller.show()
        let editor = try XCTUnwrap(editor, "the field isn't being edited")
        // The first one warms the path up; it isn't counted.
        var times: [Double] = []
        for end in 1...typed.count {
            let text = String(typed[0..<end])
            let start = ContinuousClock.now
            editor.insertText(String(typed[end - 1]), replacementRange: NSRange(location: NSNotFound, length: 0))
            let drawn = await millis(from: start) { self.titles.first == "row \(text)" }
            let time = try XCTUnwrap(drawn, "no rows for \(text)")
            if end > 1 { times.append(time) }
        }
        Self.record("keystroke to first chunk drawn: \(Self.say(times)) (budget: median under 12 ms)")
        XCTAssertLessThan(Self.percentile(times, 0.5), 12, "keystroke to first chunk over budget: \(Self.say(times))")
    }

    /// Apps on every Mac, for rows with icons.
    static let appPaths: [String] = {
        let folders = ["/System/Applications", "/System/Applications/Utilities"]
        let apps = folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { $0.hasSuffix(".app") }.sorted().map { "\(folder)/\($0)" }
        }
        return apps.isEmpty ? ["/System/Library/CoreServices/Finder.app"] : apps
    }()

    /// An app's icon as the core sends one: a PNG `data:` URL, `px` square.
    static func iconURL(_ path: String, px: Int = 128) -> String {
        let icon = NSWorkspace.shared.icon(forFile: path)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return "" }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        return "data:image/png;base64," + (rep.representation(using: .png, properties: [:])?.base64EncodedString() ?? "")
    }

    /// The rows a search for `text` finds, as the core lists apps: `count`
    /// app rows, each with its icon's key, the keys from a pool of `pool`
    /// apps (so letters share some, as they do).
    static func appRows(_ text: String, count: Int, pool: Int) -> [Item] {
        let seed = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return (1...count).map { n in
            let app = (seed + n * 7) % pool
            return Item(
                id: "app:\(text):\(n)", source: "app", title: "\(text) \(n)", subtitle: "Application \(app)",
                icon: Item.Icon(key: "app.icon.\(app)-1"), actions: ["open", "reveal"])
        }
    }

    /// The icons of a pool of `pool` apps, by key, as the fake core sends them.
    static func appIcons(pool: Int) -> [String: String] {
        var icons: [String: String] = [:]
        for app in 0..<pool { icons["app.icon.\(app)-1"] = iconURL(appPaths[app % appPaths.count]) }
        return icons
    }

    /// A burst of keys 5 ms apart, the core taking 6 ms to answer each,
    /// every answer 30 app rows with their icons (as letters typed in the
    /// main search list apps), the keys posted as macOS queues them
    /// (`postKeys`): the last key to its rows drawn, beside the same last
    /// key typed after a pause (the burst's median at most 1.5 times the
    /// pause's), and the list handed something only for answers, not
    /// per key (at most two a burst: an answer can land between two keys).
    /// Also said: how many icons each burst asked the core for, against the
    /// last word's rows' (a letter's rows replaced before they settle ask
    /// for none).
    func testBudgetBurstOfKeys() async throws {
        try budgetsOnly()
        try await burstOfKeys(apart: 5)
    }

    /// The same, the keys 80 ms apart, as a fast typist types: every
    /// letter's rows come before the next key, and the last key to its rows
    /// drawn is held to the same budget (no letter's margin, nor anything
    /// else an earlier letter left, keeps the last waiting).
    func testBudgetBurstOfKeys80ms() async throws {
        try budgetsOnly()
        try await burstOfKeys(apart: 80)
    }

    /// Keys as macOS queues them: each posted to the app's event queue at
    /// its own time, `apart` ms after the one before, from a thread of its
    /// own, whatever the main thread is doing (as a person typing doesn't
    /// wait for the panel). Returns when the last was posted; the time
    /// from then is what the person waits, the keys queued behind a busy
    /// main thread included.
    func postKeys(_ text: String, apart: Int) async -> ContinuousClock.Instant {
        let window = controller.panel.windowNumber
        // Each key's down and up, made here (where AppKit is the main
        // actor's) and posted by the thread.
        nonisolated(unsafe) let events: [[NSEvent]] = Array(text).map { character in
            let key = String(character)
            return [NSEvent.EventType.keyDown, .keyUp].compactMap { type in
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window, context: nil, characters: key, charactersIgnoringModifiers: key,
                    isARepeat: false, keyCode: Self.keyCode(key))
            }
        }
        // `postEvent(_:atStart:)` may be called from any thread (AppKit
        // says so), but Swift holds NSApplication to the main actor: it is
        // called through the runtime.
        nonisolated(unsafe) let app: NSObject = NSApplication.shared
        typealias Post = @convention(c) (AnyObject, Selector, NSEvent, Bool) -> Void
        nonisolated(unsafe) let selector = #selector(NSApplication.postEvent(_:atStart:))
        nonisolated(unsafe) let post = unsafeBitCast(app.method(for: selector), to: Post.self)
        return await withCheckedContinuation { (done: CheckedContinuation<ContinuousClock.Instant, Never>) in
            let thread = Thread {
                let start = ContinuousClock.now
                var last = start
                for (at, key) in events.enumerated() {
                    let due = start + .milliseconds(apart * at)
                    let wait = due - ContinuousClock.now
                    if wait > .zero {
                        Thread.sleep(forTimeInterval: Double(wait.components.seconds) + Double(wait.components.attoseconds) / 1e18)
                    }
                    last = ContinuousClock.now
                    for event in key { post(app, selector, event, false) }
                }
                done.resume(returning: last)
            }
            thread.start()
        }
    }

    /// A key's code on a US keyboard (enough for the budgets' words).
    nonisolated static func keyCode(_ key: String) -> UInt16 {
        let codes: [String: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
            "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38,
            "k": 40, "n": 45, "m": 46, " ": 49,
        ]
        return codes[key.lowercased()] ?? 49
    }

    /// A burst of keys `apart` ms apart, as above.
    private func burstOfKeys(apart: Int) async throws {
        let words = ["safari", "preview", "reminders", "terminal", "calendar", "messages", "contacts", "keychain"]
        let pool = 60
        var searches: [String: SearchAnswer] = [:]
        var delays: [String: Int] = [:]
        for word in words {
            for end in 1...word.count {
                let text = String(word.prefix(end))
                searches[text] = .init(sections: [
                    ResultSection(heading: "Applications", items: Self.appRows(text, count: 30, pool: pool)),
                ])
                delays[text] = 6
            }
        }
        // Rows draw their apps' icons (the art says a row with an icon key
        // shows it).
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        let core = try await start(FakeScenario(
            name: "burst", searches: searches, searchDelays: delays, icons: Self.appIcons(pool: pool)))
        let icons = IconStore.shared
        let connection = link.connection
        icons.reset()
        icons.fetch = { keys in
            try await connection.call(Contract.Methods.Icons.self, Contract.IconsParams(keys: keys))
        }
        defer {
            icons.fetch = nil
            icons.reset()
        }
        let askedKeys = { () async -> [String] in
            await self.requests(core, Contract.Methods.Icons.name).flatMap { params in
                (params.objectValue?["keys"]?.arrayValue ?? []).compactMap(\.stringValue)
            }
        }
        var handed = 0
        let inner = joined.driver.onChange
        joined.driver.onChange = { handed += 1; inner($0) }
        var times: [Double] = []
        var paused: [Double] = []
        var counts: [Int] = []
        var iconCounts: [String] = []
        // The last key after a pause: the rows for all but it drawn first,
        // their icons in.
        for word in words {
            controller.show()
            let editor = try XCTUnwrap(editor, "the field isn't being edited")
            try await Task.sleep(for: .milliseconds(100))
            let head = String(word.dropLast())
            editor.insertText(head, replacementRange: NSRange(location: NSNotFound, length: 0))
            try await eventually("\(head)'s rows") { self.titles.first == "\(head) 1" }
            try await Task.sleep(for: .milliseconds(150))
            drawNow()
            let start = await postKeys(String(word.last!), apart: apart)
            let drawn = await millis(from: start) { self.titles.first == "\(word) 1" }
            paused.append(try XCTUnwrap(drawn, "no rows for \(word)"))
            try await Task.sleep(for: .milliseconds(150))
            controller.hide()
            try await eventually("hidden") { !self.controller.panel.isVisible }
        }
        // The bursts start with no icon kept, as after the launcher starts.
        icons.reset()
        for word in words {
            controller.show()
            let editor = try XCTUnwrap(editor, "the field isn't being edited")
            try await Task.sleep(for: .milliseconds(100))
            drawNow()
            _ = editor
            handed = 0
            let askedBefore = await askedKeys().count
            let start = await postKeys(word, apart: apart)
            let drawn = await millis(from: start) { self.titles.first == "\(word) 1" }
            times.append(try XCTUnwrap(drawn, "no rows for \(word)"))
            try await Task.sleep(for: .milliseconds(150))
            counts.append(handed)
            let asked = await askedKeys().count - askedBefore
            let shown = Set(Self.appRows(word, count: 30, pool: pool).compactMap { $0.icon?.key }).count
            iconCounts.append("\(asked)/\(shown)")
            controller.hide()
            try await eventually("hidden") { !self.controller.panel.isVisible }
        }
        // A control: the same bursts typed over a list already shown (the
        // previous word's rows, the field's words chosen and typed over),
        // where the burst above starts from no rows at all.
        var overList: [Double] = []
        for (at, word) in words.enumerated() {
            let before = words[(at + words.count - 1) % words.count]
            controller.show()
            let editor = try XCTUnwrap(editor, "the field isn't being edited")
            try await Task.sleep(for: .milliseconds(100))
            editor.insertText(before, replacementRange: NSRange(location: NSNotFound, length: 0))
            try await eventually("\(before)'s rows") { self.titles.first == "\(before) 1" }
            try await Task.sleep(for: .milliseconds(150))
            drawNow()
            editor.selectAll(nil)
            let start = await postKeys(word, apart: apart)
            let drawn = await millis(from: start) { self.titles.first == "\(word) 1" }
            overList.append(try XCTUnwrap(drawn, "no rows for \(word) over \(before)'s"))
            try await Task.sleep(for: .milliseconds(150))
            controller.hide()
            try await eventually("hidden") { !self.controller.panel.isVisible }
        }
        Self.record("burst of keys \(apart) ms apart typed over a list already shown (a control): last key to its rows drawn \(Self.say(overList))")
        // Keys closer than the core answers: the list is handed the answers
        // that come, not something per key. Farther apart, every letter's.
        let perKey = apart > 6
        Self.record("burst of keys \(apart) ms apart, 30 app rows with icons each, last key to its rows drawn: \(Self.say(times)); the same key after a pause: \(Self.say(paused)); handed to the list per burst: \(counts); icons asked for per burst, of the last rows' keys: \(iconCounts) (budget: the burst's median at most 1.5 times the pause's\(perKey ? "" : ", at most 2 a burst"))")
        XCTAssertLessThanOrEqual(Self.percentile(times, 0.5), Self.percentile(paused, 0.5) * 1.5, "a burst's last key over budget (\(apart) ms apart): \(Self.say(times)) against \(Self.say(paused))")
        if !perKey {
            XCTAssertLessThanOrEqual(counts.max() ?? 0, 2, "the list was handed something per key: \(counts)")
        }
    }

    /// The core's own answers (its test server at `CORE_PIN`, its fixture
    /// world) for nothing typed and each letter of `safari`, `zoom` and
    /// `notes`: the empty query's 181 rows (Suggestions, Commands, Getting
    /// Started), a first letter's 55 to 67, later letters' 8 to 67.
    static func coreAnswers() throws -> [String: SearchAnswer] {
        let url = Snapshot.repo.appendingPathComponent("Tests/LauncherKitTests/Fixtures/core/first-letters.json")
        let wire = try JSONDecoder().decode([String: Contract.NativeSearchAnswer].self, from: Data(contentsOf: url))
        return wire.mapValues(SearchAnswer.init)
    }

    /// Runs `block` once, the next time the main run loop is about to wait,
    /// at `order` among its observers.
    static func beforeWaiting(order: CFIndex, _ block: @escaping @MainActor () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, order
        ) { _, _ in
            MainActor.assumeIsolated { block() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// The first letter, as a fast typist types it: from the empty query's
    /// suggestions (the core's own 181 rows, shown and settled), each
    /// letter of a word typed 80 ms after the last, the core's own answers
    /// with their app icons. Each letter's points as the trace stamps them,
    /// from the key; the first letter's answer in (`fromSocket`) to laid
    /// out, the main thread's part, within 15 ms of the later letters'
    /// (from the third on) at the median. Also said: the same first
    /// letter after a pause, and how long the list took to take each
    /// answer (the model and the panel's face, before SwiftUI's update).
    func testBudgetFirstLetter() async throws {
        try budgetsOnly()
        var searches = try Self.coreAnswers()
        let empty = try XCTUnwrap(searches.removeValue(forKey: ""), "no answer for nothing typed")
        let words = ["safari", "zoom", "notes"]
        let keys = Set((searches.values + [empty]).flatMap { $0.sections.flatMap { $0.items.compactMap { $0.icon?.key } } })
        var iconURLs: [String: String] = [:]
        for (at, key) in keys.sorted().enumerated() { iconURLs[key] = Self.iconURL(Self.appPaths[at % Self.appPaths.count]) }
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        _ = try prepare(FakeScenario(
            name: "first letter", searches: searches, searchDelays: searches.mapValues { _ in 1 },
            shown: .init(search: empty), icons: iconURLs))
        var lines: [String] = []
        joined.driver.search.trace = LauncherTrace(sink: { lines.append($0) })
        try await connect()
        let icons = IconStore.shared
        let connection = link.connection
        icons.reset()
        icons.fetch = { keys in
            try await connection.call(Contract.Methods.Icons.self, Contract.IconsParams(keys: keys))
        }
        defer {
            icons.fetch = nil
            icons.reset()
        }
        var taking: [Double] = []
        // For each traced query, by its id: when the list began to take its
        // answer, when it had, and when the frame with it was committed
        // (epoch ms), to say where the main thread's part goes.
        var marks: [String: (took: Double, taken: Double, committed: Double?)] = [:]
        // And the hosting views' layout passes (SwiftUI's update) in that
        // time, by view.
        var hosting: [String: Double] = [:]
        var hosts: [String: [String: Double]] = [:]
        var steps: [String: [Double]] = [:]
        HostTiming.timed = { name, ms in hosting[name, default: 0] += ms }
        defer { HostTiming.timed = nil }
        let driver: PanelDriver = joined.driver
        let inner = driver.onChange
        driver.onChange = { shown in
            let id = driver.search.trace?.awaitingLayout
            let took = LauncherTrace.epochMs()
            let start = ContinuousClock.now
            if let id, marks[id] == nil { hosting = [:] }
            inner(shown)
            taking.append(Self.ms(since: start))
            guard let id, marks[id] == nil else { return }
            marks[id] = (took, LauncherTrace.epochMs(), nil)
            AfterCommit.once {
                marks[id]?.committed = LauncherTrace.epochMs()
                hosts[id] = hosting
            }
            // The run loop's turn ending (its first observer before it
            // waits) and the moment before Core Animation's commit (its
            // observer is at 2,000,000): the turn's rest, then the updates
            // run before the commit, then the commit.
            for (order, at) in [(CFIndex(0), 0), (CFIndex(1_999_999), 1)] {
                Self.beforeWaiting(order: order) { steps[id, default: [0, 0]][at] = LauncherTrace.epochMs() }
            }
        }
        let objects = { (word: String) -> [[String: Any]?] in
            (1...word.count).map { end in
                let q = String(word.prefix(end))
                guard let line = lines.last(where: { $0.contains(#""q":"\#(q)""#) }) else { return nil }
                return try? JSONSerialization.jsonObject(
                    with: Data(line.dropFirst(LauncherTrace.prefix.count).utf8)) as? [String: Any]
            }
        }
        let points = { (word: String) -> [[String: Double]?] in
            objects(word).map { $0?["ms"] as? [String: Double] }
        }
        // A query's main-thread part in three: its answer in to the list
        // taking it (waiting for the main thread), the list taking it, and
        // that to the frame committed (SwiftUI's update and the commit).
        let parts = { (object: [String: Any]?) -> (wait: Double, take: Double, commit: Double)? in
            guard let object, let id = object["id"] as? String, let at = object["at"] as? Double,
                  let came = (object["ms"] as? [String: Double])?["fromSocket"],
                  let mark = marks[id], let committed = mark.committed
            else { return nil }
            return (mark.took - (at + came), mark.taken - mark.took, committed - mark.taken)
        }
        var firstParts: [(wait: Double, take: Double, commit: Double)] = []
        var laterParts: [(wait: Double, take: Double, commit: Double)] = []
        var firstIds: [String] = []
        var laterIds: [String] = []
        let laidOut = { (word: String) -> [Double?] in points(word).map { $0?["laidOut"] } }
        // The first letters' and the third on's answers in (fromSocket), to
        // tell the main thread's part from the socket's.
        var firstIn: [Double] = []
        var laterIn: [Double] = []
        // From the answer in to its rows laid out: the main thread's part.
        var firstMain: [Double] = []
        var laterMain: [Double] = []
        var swapMain: [Double] = []
        let suggestions = { () async throws in
            self.controller.show()
            try await self.eventually("the suggestions") { self.controller.results.shown.rows.count == 181 }
            // As a person reads them (a results row is drawn ahead
            // meanwhile).
            try await Task.sleep(for: .milliseconds(200))
            self.drawNow()
        }
        let hide = { () async throws in
            try await Task.sleep(for: .milliseconds(150))
            self.controller.hide()
            try await self.eventually("hidden") { !self.controller.panel.isVisible }
        }
        var firsts: [Double] = []
        var seconds: [Double] = []
        var laters: [Double] = []
        var paused: [Double] = []
        var takingFirst: [Double] = []
        for _ in 0..<4 {
            for word in words {
                try await suggestions()
                let editor = try XCTUnwrap(editor, "the field isn't being edited")
                lines.removeAll()
                taking.removeAll()
                for (at, character) in word.enumerated() {
                    editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
                    if at == 0 {
                        try await eventually("\(character)'s rows") { !taking.isEmpty }
                        takingFirst.append(taking[0])
                    }
                    try await Task.sleep(for: .milliseconds(80))
                }
                try await eventually("\(word)'s line") { laidOut(word).last.flatMap { $0 } != nil }
                let times = laidOut(word)
                let all = points(word)
                if let first = all[0]?["fromSocket"] { firstIn.append(first) }
                laterIn.append(contentsOf: all.dropFirst(2).compactMap { $0?["fromSocket"] })
                let main = { (ms: [String: Double]?) -> Double? in
                    guard let ms, let laid = ms["laidOut"], let came = ms["fromSocket"] else { return nil }
                    return laid - came
                }
                if let first = main(all[0]) { firstMain.append(first) }
                let each = objects(word)
                if let first = parts(each[0]) { firstParts.append(first) }
                laterParts.append(contentsOf: each.dropFirst(2).compactMap(parts))
                if let id = each[0]?["id"] as? String { firstIds.append(id) }
                laterIds.append(contentsOf: each.dropFirst(2).compactMap { $0?["id"] as? String })
                laterMain.append(contentsOf: all.dropFirst(2).compactMap(main))
                firsts.append(try XCTUnwrap(times[0], "no laidOut for \(word.prefix(1))"))
                if let second = times[1] { seconds.append(second) }
                laters.append(contentsOf: times.dropFirst(2).compactMap { $0 })
                // A control: the word replaced by another's first letter,
                // results for results with every row in sight changed
                // (no row changes kind).
                let other = String(words[(words.firstIndex(of: word)! + 1) % words.count].first!)
                editor.selectAll(nil)
                editor.insertText(other, replacementRange: NSRange(location: NSNotFound, length: 0))
                let otherLine = { () -> [String: Double]? in
                    guard let line = lines.last(where: { $0.contains(#""q":"\#(other)""#) }),
                          let object = try? JSONSerialization.jsonObject(
                              with: Data(line.dropFirst(LauncherTrace.prefix.count).utf8)) as? [String: Any]
                    else { return nil }
                    return object["ms"] as? [String: Double]
                }
                try await eventually("\(other)'s line") { otherLine()?["laidOut"] != nil }
                if let swapped = main(otherLine()) { swapMain.append(swapped) }
                try await hide()

                // The same first letter, nothing typed after it.
                try await suggestions()
                let again = try XCTUnwrap(self.editor, "the field isn't being edited")
                lines.removeAll()
                again.insertText(String(word.first!), replacementRange: NSRange(location: NSNotFound, length: 0))
                try await eventually("\(word.prefix(1))'s line") { laidOut(String(word.prefix(1))).first.flatMap { $0 } != nil }
                paused.append(try XCTUnwrap(laidOut(String(word.prefix(1)))[0]))
                try await hide()
            }
        }
        Self.record("first letter from the suggestions (181 rows to 55-67), keys 80 ms apart, laidOut: first \(Self.say(firsts)); second \(Self.say(seconds)); third on \(Self.say(laters)); a first letter alone \(Self.say(paused)); the first answer taken by the list in \(Self.say(takingFirst)); answers in (fromSocket): first \(Self.say(firstIn)), third on \(Self.say(laterIn)); answer in to laid out: first \(Self.say(firstMain)), third on \(Self.say(laterMain)) (budget: the first letter's answer in to laid out, median, within 15 ms of the third on's; the answer's way in grows with its size in a debug build, as the fake core writes it and the launcher reads it)")
        let say = { (all: [(wait: Double, take: Double, commit: Double)]) in
            "waiting for the main thread \(Self.say(all.map { $0.wait })), the list taking it \(Self.say(all.map { $0.take })), to the frame committed \(Self.say(all.map { $0.commit }))"
        }
        Self.record("first letter's main-thread part: \(say(firstParts)); third on: \(say(laterParts))")
        let hostsOf = { (ids: [String]) -> String in
            let names = Set(ids.flatMap { hosts[$0]?.keys.map { $0 } ?? [] }).sorted()
            return names.map { name in "\(name) \(Self.say(ids.compactMap { hosts[$0].map { $0[name] ?? 0 } }))" }.joined(separator: ", ")
        }
        Self.record("first letter's layout passes, by hosting view: \(hostsOf(firstIds)); third on: \(hostsOf(laterIds))")
        let stepsOf = { (ids: [String]) -> String in
            let split = ids.compactMap { id -> (Double, Double, Double)? in
                guard let mark = marks[id], let committed = mark.committed, let step = steps[id], step[0] > 0, step[1] > 0
                else { return nil }
                return (step[0] - mark.taken, step[1] - step[0], committed - step[1])
            }
            return "the turn's rest \(Self.say(split.map { $0.0 })), updates before the commit \(Self.say(split.map { $0.1 })), the commit \(Self.say(split.map { $0.2 }))"
        }
        Self.record("results replaced by another letter's (every row in sight changes, none changes kind), answer in to laid out: \(Self.say(swapMain)); the first letter's \(Self.say(firstMain)), the third on's \(Self.say(laterMain))")
        Self.record("first letter's frame, in steps: \(stepsOf(firstIds)); third on: \(stepsOf(laterIds))")
        XCTAssertLessThan(Self.percentile(firstMain, 0.5), Self.percentile(laterMain, 0.5) + 15,
                          "the first letter over budget: \(Self.say(firstMain)) against \(Self.say(laterMain))")
    }

    /// 500 rows scrolled a frame at a time, each frame laid out and drawn
    /// within 1/120 s: no more than one frame in twenty over.
    func testBudgetScrolling500Rows() async throws {
        try budgetsOnly()
        let rows = (1...500).map { Self.row("Row \($0)") }
        _ = try await start(FakeScenario(
            name: "scrolling",
            shown: .init(search: .init(sections: [ResultSection(heading: "Rows", items: rows)]))))
        controller.show()
        try await eventually("500 rows") { self.titles.count == 500 }
        drawNow()
        let view = try XCTUnwrap(NativeListTests.find(ResultScrollView.self, in: controller.panel.contentView))
        let bottom = max(0, (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height)
        XCTAssertGreaterThan(bottom, 10_000, "the 500 rows aren't all in the list")
        let frame = 1000.0 / 120
        var times: [Double] = []
        var y = 0.0
        var step = 24.0
        for _ in 0..<480 {
            y += step
            if y >= bottom || y <= 0 {
                y = min(max(y, 0), bottom)
                step = -step
            }
            let start = ContinuousClock.now
            view.contentView.scroll(to: CGPoint(x: 0, y: y))
            view.reflectScrolledClipView(view.contentView)
            drawNow()
            times.append(Self.ms(since: start))
            await Task.yield()
        }
        let over = times.filter { $0 > frame }.count
        Self.record(String(format: "scrolling 500 rows: %@; %d of %d frames over %.2f ms (budget: 120 fps, at most 1 in 20 over)",
                           Self.say(times), over, times.count, frame))
        XCTAssertLessThanOrEqual(over, times.count / 20, "scrolling over budget: \(Self.say(times))")
    }

    /// The trace's lines (`OFFLANE_TRACE=launcher`) as JSON objects, from
    /// what a sink kept.
    static func traced(_ lines: [String]) -> [[String: Any]] {
        lines.compactMap { line in
            try? JSONSerialization.jsonObject(with: Data(line.dropFirst(LauncherTrace.prefix.count).utf8)) as? [String: Any]
        }
    }

    /// The trace's scroll line: a list of 500 file rows scrolled by the
    /// person (a step every 8 ms, down and back, about three seconds),
    /// then left still; the line says the frames the display link fired
    /// for and those it skipped. Said, not judged: what a runner's display
    /// link does is the runner's.
    func testBudgetTraceScrolling500FileRows() async throws {
        try budgetsOnly()
        let rows = (1...500).map { n in
            Item(id: "file:/Users/test/Documents/Report \(n).pdf", source: "file", title: "Report \(n).pdf",
                 subtitle: "~/Documents", actions: ["open", "reveal"])
        }
        _ = try prepare(FakeScenario(
            name: "files", shown: .init(search: .init(sections: [ResultSection(heading: "Files", items: rows)]))))
        var lines: [String] = []
        joined.driver.search.trace = LauncherTrace(sink: { lines.append($0) })
        try await connect()
        controller.show()
        try await eventually("500 rows") { self.titles.count == 500 }
        drawNow()
        let view = try XCTUnwrap(NativeListTests.find(ResultScrollView.self, in: controller.panel.contentView))
        let bottom = max(0, (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height)
        var found: [[String: Any]] = []
        for _ in 0..<3 {
            lines.removeAll()
            var y = 0.0
            var step = 40.0
            for _ in 0..<360 {
                y += step
                if y >= bottom || y <= 0 {
                    y = min(max(y, 0), bottom)
                    step = -step
                }
                view.contentView.scroll(to: CGPoint(x: 0, y: y))
                view.reflectScrolledClipView(view.contentView)
                try await Task.sleep(for: .milliseconds(8))
            }
            try await eventually("the scroll's line") { Self.traced(lines).contains { $0["what"] as? String == "scroll" } }
            found.append(contentsOf: Self.traced(lines).filter { $0["what"] as? String == "scroll" })
        }
        let said = found.map { object -> String in
            let frames = object["frames"] as? [String: Int] ?? [:]
            let ms = (object["ms"] as? [String: Double])?["scrolled"] ?? 0
            return String(format: "%d drawn, %d dropped in %.0f ms", frames["drawn"] ?? 0, frames["dropped"] ?? 0, ms)
        }
        Self.record("trace, scrolling 500 file rows (a step every 8 ms, about 3 s): \(said.joined(separator: "; ")); a line: \(lines.last ?? "none")")
        XCTAssertEqual(found.count, 3, "a line for each scroll")
        XCTAssertTrue(found.allSatisfy { $0["rows"] as? Int == 500 })
    }

    /// The trace's moments, with keys as macOS sends them: ⌘K on a row and
    /// Esc closing it, ↵ opening a list view (Clipboard History) and a grid
    /// view (Character Finder) and Esc back to the list, each from the key
    /// to its first frame, 5 rounds. Said, with the median of each.
    func testBudgetTraceMoments() async throws {
        try budgetsOnly()
        let list = try Self.pushed("19-list-view")
        let grid = try Self.pushed("43-grid-characters")
        let push = { (view: Contract.PushViewData) throws -> JSONValue in
            try ["kind": "push", "viewId": .string(view.viewId), "view": JSONValue(encoding: view.view)]
        }
        let clipboard = Self.row("Clipboard History", "command")
        let characters = Self.row("Character Finder", "command")
        _ = try prepare(FakeScenario(
            name: "moments",
            searches: [
                "clip": .init(sections: [ResultSection(heading: "Commands", items: [clipboard])]),
                "char": .init(sections: [ResultSection(heading: "Commands", items: [characters])]),
            ],
            actions: [clipboard.id: [.init(id: "copy-deep-link", title: "Copy Deep Link", group: "main")]],
            runs: [clipboard.id: [try push(list)], characters.id: [try push(grid)]]))
        var lines: [String] = []
        joined.driver.search.trace = LauncherTrace(sink: { lines.append($0) })
        try await connect()
        let moments = { (what: String) in Self.traced(lines).filter { $0["what"] as? String == what } }
        let esc = { try self.send("\u{1b}", keyCode: 53, flags: []) }
        let enter = { try self.send("\r", keyCode: 36, flags: []) }
        for _ in 0..<5 {
            controller.show()
            try type("clip")
            try await eventually("the row") { self.titles == ["Clipboard History"] }
            try await Task.sleep(for: .milliseconds(100))
            try send("k", keyCode: 40)
            try await eventually("⌘K") { self.controller.actions.isOpen }
            try await Task.sleep(for: .milliseconds(100))
            try esc()
            try await eventually("⌘K closed") { !self.controller.actions.isOpen }
            try await Task.sleep(for: .milliseconds(100))
            try enter()
            try await eventually("the list view") { self.controller.views.top?.viewId == list.viewId }
            try await Task.sleep(for: .milliseconds(100))
            try esc()
            try await eventually("back") { self.controller.views.top == nil }
            try await Task.sleep(for: .milliseconds(100))
            controller.hide()
            try await eventually("hidden") { !self.controller.panel.isVisible }

            controller.show()
            try type("char")
            try await eventually("the row") { self.titles == ["Character Finder"] }
            try await Task.sleep(for: .milliseconds(100))
            try enter()
            try await eventually("the grid view") { self.controller.views.top?.viewId == grid.viewId }
            try await Task.sleep(for: .milliseconds(100))
            try esc()
            try await eventually("back") { self.controller.views.top == nil }
            try await Task.sleep(for: .milliseconds(100))
            controller.hide()
            try await eventually("hidden") { !self.controller.panel.isVisible }
        }
        let times = { (what: String, of: String) -> [Double] in
            moments(what).filter { $0["of"] as? String == of }.compactMap { ($0["ms"] as? [String: Double])?["firstFrame"] }
        }
        let listTitle = "Search Snippets"
        let gridTitle = "Character Finder"
        let opened = times("actions", "⌘K")
        let closed = times("back", "⌘K")
        let listOpened = times("view", listTitle)
        let gridOpened = times("view", gridTitle)
        let back = times("back", listTitle) + times("back", gridTitle)
        Self.record("trace, key to first frame: ⌘K opened \(Self.say(opened)); ⌘K closed (Esc) \(Self.say(closed)); a list view (\(listTitle)) \(Self.say(listOpened)); a grid view (\(gridTitle)) \(Self.say(gridOpened)); Esc back to the list \(Self.say(back)); a line: \(lines.first { $0.contains(#""what":"view""#) } ?? "none")")
        XCTAssertEqual(opened.count, 5, "a line for each ⌘K")
        XCTAssertEqual(closed.count, 5, "a line for each ⌘K closed")
        XCTAssertEqual(listOpened.count, 5, "a line for each list view")
        XCTAssertEqual(gridOpened.count, 5, "a line for each grid view")
        XCTAssertEqual(back.count, 10, "a line for each Esc back")
    }
}
#endif
