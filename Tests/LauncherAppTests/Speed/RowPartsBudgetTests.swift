#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import SwiftUI
import XCTest
@testable import LauncherApp

/// The rows a swap draws, as an observed list.
@MainActor @Observable
final class SwapRows {
    var items: [Item] = []
}

/// Set once, from any thread.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

/// A screen of rows, each drawn by `row`.
struct SwapView<Row: View>: View {
    let rows: SwapRows
    let row: (Item, Int) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rows.items.count, id: \.self) { index in
                row(rows.items[index], index)
            }
        }
        .frame(width: Look.panelWidth, alignment: .topLeading)
        .panelLook()
    }
}

extension PanelCoreTests {
    /// What a screen of new rows costs, part by part: 14 rows swapped
    /// between the suggestions' and a letter's (every row changes), drawn
    /// as a whole row, and as each of its parts alone (its words, its
    /// picture, what VoiceOver has of it); and the same rows set again (no
    /// change), for the floor. Said, not held to a number: it says where a
    /// new answer's rows spend their time.
    func testBudgetRowParts() async throws {
        try budgetsOnly()
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        let art = try XCTUnwrap(ArtStore.shared)
        let answers = try Self.coreAnswers()
        let a = Array(try XCTUnwrap(answers[""]).sections.flatMap(\.items).prefix(14))
        let b = Array(try XCTUnwrap(answers["s"]).sections.flatMap(\.items).prefix(14))
        XCTAssertEqual(a.count, 14)
        XCTAssertEqual(b.count, 14)

        func measure<Row: View>(_ name: String, _ row: @escaping (Item, Int) -> Row) async -> String {
            let rows = SwapRows()
            rows.items = a
            let window = NSPanel(
                contentRect: CGRect(x: 40, y: 40, width: Look.panelWidth, height: 14 * Look.rowHeight + 40),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: SwapView(rows: rows, row: row))
            host.frame = window.contentLayoutRect
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            let draw = {
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
            }
            draw()
            // Both sets drawn once, as the launcher has drawn rows before.
            for set in [b, a, b, a] {
                rows.items = set
                draw()
                try? await Task.sleep(for: .milliseconds(20))
            }
            var swapped: [Double] = []
            var same: [Double] = []
            for round in 0..<24 {
                let set = round.isMultiple(of: 2) ? b : a
                let start = ContinuousClock.now
                rows.items = set
                draw()
                swapped.append(Self.ms(since: start))
                try? await Task.sleep(for: .milliseconds(20))
                let again = ContinuousClock.now
                rows.items = set
                draw()
                same.append(Self.ms(since: again))
                try? await Task.sleep(for: .milliseconds(20))
            }
            return "\(name): every row new \(Self.say(swapped)); the same rows \(Self.say(same))"
        }

        var lines: [String] = []
        lines.append(await measure("whole rows") { item, index in
            ResultRow(item: item, index: index, active: index == 0, numbers: false, aliases: [:], count: 14)
        })
        lines.append(await measure("their words alone") { item, _ in
            HStack(spacing: 0) {
                Text(item.title).launcherText(Look.Font.row, .white)
                Text(item.subtitle ?? "").launcherText(Look.Font.row, .gray).padding(.leading, Look.rowGap)
                Spacer(minLength: 0)
                Text(RowLook.label(for: item)).launcherText(Look.Font.row, .gray)
            }
            .frame(height: Look.rowHeight)
        })
        lines.append(await measure("their pictures alone") { item, _ in
            RowPicture(picture: RowLook.picture(for: item, art: art))
                .frame(maxWidth: .infinity, minHeight: Look.rowHeight, maxHeight: Look.rowHeight, alignment: .leading)
        })
        lines.append(await measure("what VoiceOver has of them alone") { item, index in
            Color.clear
                .frame(height: Look.rowHeight)
                .modifier(RowAccessibility(
                    speech: RowSpeech(item: item, index: index, count: 14), index: index, active: index == 0))
        })
        Self.record("a screen of rows (14) swapped between the suggestions' and a letter's, laid out and drawn: " + lines.joined(separator: "; "))
        try await profileWholeRows(a, b)
    }

    /// The whole rows swapped for a few seconds, the main thread sampled
    /// meanwhile by macOS's `sample` (row-swap-sample.txt with the
    /// budgets): where a screen of new rows spends its time.
    private func profileWholeRows(_ a: [Item], _ b: [Item]) async throws {
        let rows = SwapRows()
        rows.items = a
        let window = NSPanel(
            contentRect: CGRect(x: 40, y: 40, width: Look.panelWidth, height: 14 * Look.rowHeight + 40),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: SwapView(rows: rows) { item, index in
            ResultRow(item: item, index: index, active: index == 0, numbers: false, aliases: [:], count: 14)
        })
        host.frame = window.contentLayoutRect
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let out = Snapshot.outFolder.appendingPathComponent("row-swap-sample.txt")
        try? FileManager.default.createDirectory(at: Snapshot.outFolder, withIntermediateDirectories: true)
        let sampler = Process()
        sampler.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        sampler.arguments = [String(ProcessInfo.processInfo.processIdentifier), "4", "1", "-mayDie", "-file", out.path]
        // It says when it begins sampling ("Sampling process ..."): the
        // swaps that count start then.
        let said = Pipe()
        let began = Flag()
        said.fileHandleForReading.readabilityHandler = { handle in
            if String(decoding: handle.availableData, as: UTF8.self).contains("Sampling") { began.set() }
        }
        sampler.standardOutput = said
        sampler.standardError = said
        do { try sampler.run() } catch {
            Self.record("row swap profile: sample couldn't start (\(error))")
            return
        }
        defer { said.fileHandleForReading.readabilityHandler = nil }
        // Swapping from before it begins (it can take many seconds) until
        // its four seconds are over: its samples all fall on swaps.
        let waited = ContinuousClock.now
        var start: ContinuousClock.Instant?
        var swaps = 0
        while Self.ms(since: waited) < 60000 {
            if start == nil, began.isSet { start = .now }
            if let start, Self.ms(since: start) > 4500 { break }
            rows.items = swaps.isMultiple(of: 2) ? b : a
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            swaps += 1
        }
        guard let start else {
            // Its word on beginning held back (its output buffered): a
            // minute of swaps holds its four seconds all the same.
            Self.record("row swap profile: \(swaps) swaps of 14 rows in 60 s, 4 s of them sampled, to row-swap-sample.txt")
            return
        }
        Self.record("row swap profile: \(swaps) swaps of 14 rows in \(Int(Self.ms(since: start))) ms while sampled, to row-swap-sample.txt (sample began \(Int(Self.ms(since: waited) - Self.ms(since: start))) ms after it was started)")
    }
}
#endif
