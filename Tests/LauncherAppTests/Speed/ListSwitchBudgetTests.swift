#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The list's own part of a key: one answer's rows put in place of
/// another's, laid out, drawn and committed, timed apart from the core and
/// the socket. The rows are the core's own (the fixture's answers, taken
/// as the panel showed them); each switch is also timed with one of its
/// differences taken away, to say what the first letter's switch from the
/// suggestions costs beyond a later key's.
extension PanelCoreTests {
    func testBudgetListSwitch() async throws {
        try budgetsOnly()
        var searches = try Self.coreAnswers()
        let empty = try XCTUnwrap(searches.removeValue(forKey: ""), "no answer for nothing typed")
        let keys = Set((searches.values + [empty]).flatMap { $0.sections.flatMap { $0.items.compactMap { $0.icon?.key } } })
        var iconURLs: [String: String] = [:]
        for (at, key) in keys.sorted().enumerated() { iconURLs[key] = Self.iconURL(Self.appPaths[at % Self.appPaths.count]) }
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        _ = try prepare(FakeScenario(
            name: "list switch", searches: searches, searchDelays: searches.mapValues { _ in 1 },
            shown: .init(search: empty), icons: iconURLs))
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
        controller.show()
        try await eventually("the suggestions") { self.controller.results.shown.rows.count == 181 }
        try await Task.sleep(for: .milliseconds(300))
        var shown: [String: ResultsShown] = ["": controller.results.shown]
        for query in ["s", "sa", "z", "zo", "n", "no"] {
            let editor = try XCTUnwrap(editor, "the field isn't being edited")
            editor.selectAll(nil)
            editor.insertText(query, replacementRange: NSRange(location: NSNotFound, length: 0))
            try await eventually("\(query)'s rows") {
                self.controller.results.shown.query == query && !self.controller.results.shown.rows.isEmpty
            }
            try await Task.sleep(for: .milliseconds(300))
            shown[query] = controller.results.shown
        }
        // Every icon fetched and drawn once, as the bench's are by then.
        for (_, rows) in shown {
            controller.results.update(rows)
            drawNow()
            try await Task.sleep(for: .milliseconds(150))
        }
        // The keys are done with: nothing more comes from the core.
        let results = controller.results
        var lines: [String] = []

        /// Times `to` put in place of `from`, `rounds` times: the list
        /// taking it, its layout, its drawing and Core Animation's commit.
        func time(_ name: String, _ from: ResultsShown, _ to: ResultsShown, margin: Bool = true) async throws {
            var take: [Double] = []
            var layout: [Double] = []
            var display: [Double] = []
            var commit: [Double] = []
            var total: [Double] = []
            var hosts: [String: [Double]] = [:]
            for _ in 0..<16 {
                results.update(from)
                drawNow()
                CATransaction.flush()
                // The margin is built on the next turn, as between keys.
                try await Task.sleep(for: .milliseconds(margin ? 150 : 0))
                if margin { drawNow(); CATransaction.flush() }
                try await Task.sleep(for: .milliseconds(margin ? 80 : 0))
                var hosting: [String: Double] = [:]
                HostTiming.timed = { name, ms in hosting[name, default: 0] += ms }
                let start = ContinuousClock.now
                results.update(to)
                let taken = Self.ms(since: start)
                controller.panel.contentView?.layoutSubtreeIfNeeded()
                let laid = Self.ms(since: start)
                controller.panel.displayIfNeeded()
                let drawn = Self.ms(since: start)
                CATransaction.flush()
                let committed = Self.ms(since: start)
                HostTiming.timed = nil
                for (name, ms) in hosting { hosts[name, default: []].append(ms) }
                take.append(taken)
                layout.append(laid - taken)
                display.append(drawn - laid)
                commit.append(committed - drawn)
                total.append(committed)
                try await Task.sleep(for: .milliseconds(40))
            }
            let med = { (values: [Double]) in String(format: "%.2f", Self.percentile(values, 0.5)) }
            lines.append("\(name): \(med(total)) ms (take \(med(take)), layout \(med(layout)), display \(med(display)), commit \(med(commit)); hosts' layout: \(hosts.keys.sorted().map { "\($0) \(med(hosts[$0]!))" }.joined(separator: " ")))")
        }

        func footer(_ rows: ResultsShown, from other: ResultsShown) -> ResultsShown {
            var next = rows
            next.footer = other.footer
            return next
        }
        let e = try XCTUnwrap(shown[""])
        let s = try XCTUnwrap(shown["s"])
        let sa = try XCTUnwrap(shown["sa"])
        let z = try XCTUnwrap(shown["z"])
        /// Each row with only its picture: the same title, no subtitle.
        func picturesOnly(_ rows: ResultsShown) -> ResultsShown {
            var next = rows
            next.sections = rows.sections.map { section in
                ResultSection(heading: section.heading, items: section.items.map { item in
                    Item(id: item.id, source: item.source, title: "Row", icon: item.icon, actions: item.actions)
                })
            }
            return next
        }
        func noSubtitles(_ rows: ResultsShown) -> ResultsShown {
            var next = rows
            next.sections = rows.sections.map { section in
                ResultSection(heading: section.heading, items: section.items.map { item in
                    Item(id: item.id, source: item.source, title: item.title, icon: item.icon, actions: item.actions)
                })
            }
            return next
        }
        let art = try XCTUnwrap(ArtStore.shared)
        /// Times the switch with every row given one picture.
        func onePicture(_ name: String, _ from: ResultsShown, _ to: ResultsShown) async throws {
            let one = RowLook.Picture.lineIcon(name: "File", tile: "system")
            results.pictures = Dictionary((from.rows + to.rows).map { ($0.id, one) }, uniquingKeysWith: { a, _ in a })
            try await time(name, from, to)
            results.pictures = [:]
        }
        for _ in 0..<2 {
            lines.removeAll()
            try await time("\"\" to s", e, s)
            try await time("s to sa", s, sa)
            try await time("sa to s", sa, s)
            try await time("\"\" to z", e, z)
            try await time("\"\" to sa", e, sa)
            try await onePicture("\"\" to s, one picture for every row", e, s)
            try await onePicture("s to sa, one picture for every row", s, sa)
            try await onePicture("sa to s, one picture for every row", sa, s)
            try await onePicture("\"\" to z, one picture for every row", e, z)
            try await time("\"\" to s, each row only its picture", picturesOnly(e), picturesOnly(s))
            try await time("sa to s, each row only its picture", picturesOnly(sa), picturesOnly(s))
            try await time("\"\" to s, no subtitles", noSubtitles(e), noSubtitles(s))
            try await time("\"\" to s, the same footer", footer(e, from: s), s)
            try await time("s, only its footer changed", footer(s, from: e), s)
            try await time("s to sa, the footer changed", footer(s, from: e), sa)
        }
        // Each picture of the rows in sight drawn on its own, as an image.
        var each: [String] = []
        for rows in [s, sa, z] {
            for item in rows.rows.prefix(14) {
                let picture = RowLook.picture(for: item, art: art)
                var times: [Double] = []
                for _ in 0..<20 {
                    let start = ContinuousClock.now
                    let renderer = ImageRenderer(content: RowPicture(picture: picture))
                    renderer.scale = 2
                    _ = renderer.cgImage
                    times.append(Self.ms(since: start))
                }
                each.append(String(format: "%@ %.2f", item.title, Self.percentile(times, 0.5)))
            }
        }
        Self.record("each picture drawn alone as an image, median ms: " + each.joined(separator: ", "))
        Self.record("the list switched from one answer's rows to another's, median of 16, the second of two passes (taking it, layout, display, commit): " + lines.joined(separator: "; "))
    }
}
#endif
