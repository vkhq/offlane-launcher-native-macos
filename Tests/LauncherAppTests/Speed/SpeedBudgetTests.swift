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
        _ = try await start(Self.hubScenario)
        let mac = TestHotkeys()
        _ = hub(mac)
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

    /// A keystroke in the field to the core's first rows for it drawn, over
    /// the socket: under 12 ms at the median.
    func testBudgetKeystrokeToFirstChunk() async throws {
        try budgetsOnly()
        let typed = Array("abcdefghijklmnopqrstuvwxyzabcd")
        var searches: [String: LauncherAnswers.Search] = [:]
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

    /// 500 rows scrolled a frame at a time, each frame laid out and drawn
    /// within 1/120 s: no more than one frame in twenty over.
    func testBudgetScrolling500Rows() async throws {
        try budgetsOnly()
        let rows = (1...500).map { Self.row("Row \($0)") }
        _ = try await start(FakeScenario(
            name: "scrolling",
            shown: .init(search: .init(sections: [ResultSection(heading: "Rows", items: rows)]))))
        controller.reduceMotion = { true }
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
}
#endif
