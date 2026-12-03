#if canImport(AppKit)
import AppKit
import Quartz
import XCTest

@testable import LauncherApp

/// Temporary: how Quick Look's window goes away on the runner, sequence by
/// sequence. Fails on purpose so its report shows in the log.
@MainActor
final class QuickLookProbeTests: XCTestCase {
    func testProbe() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController(fonts: try InterFonts(folder: FontSpikeTests.folder))
        let effects = AppEffects(panel: controller, pasteboard: NSPasteboard(name: .init("probe-\(UUID())")))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("probe-\(UUID()).txt")
        try Data("probe".utf8).write(to: url)
        var report: [String] = []
        let ql = { QLPreviewPanel.shared()! }

        func state() -> String {
            let p = ql()
            return "vis=\(p.isVisible) occ=\(p.occlusionState.contains(.visible)) a=\(p.alphaValue) key=\(p.isKeyWindow) url=\(effects.previews.url != nil) ctl=\(p.currentController.map { "\(type(of: $0))" } ?? "nil")"
        }
        func timeline(_ name: String, ms: Int = 2500) async {
            var last = ""
            var lines: [String] = []
            let start = Date()
            while Date().timeIntervalSince(start) * 1000 < Double(ms) {
                let s = state()
                if s != last { lines.append("  +\(Int(Date().timeIntervalSince(start) * 1000))ms \(s)"); last = s }
                try? await Task.sleep(for: .milliseconds(20))
            }
            report.append("[\(name)]\n" + lines.joined(separator: "\n"))
        }
        func reset() async {
            effects.previews.close()
            if ql().isVisible { ql().orderOut(nil) }
            for _ in 0..<150 where ql().isVisible { try? await Task.sleep(for: .milliseconds(20)) }
            controller.show()
            try? await Task.sleep(for: .milliseconds(200))
        }
        func open() async {
            try? effects.quickLook(url.path)
            for _ in 0..<250 where !ql().isVisible { try? await Task.sleep(for: .milliseconds(20)) }
        }
        func openSettled() async {
            await open()
            try? await Task.sleep(for: .milliseconds(1000))
        }

        let scenarios: [(String, Bool, () async -> Void)] = [
            ("previews.close once", false, { effects.previews.close() }),
            ("orderOut twice at once", false, { ql().orderOut(nil); ql().orderOut(nil) }),
            ("controller.hide then previews.close", false, { controller.hide(); effects.previews.close() }),
            ("controller.hide only", false, { controller.hide() }),
            ("ql orderOut then panel orderOut", false, { ql().orderOut(nil); controller.panel.orderOut(nil) }),
            ("panel orderOut then ql orderOut", false, { controller.panel.orderOut(nil); ql().orderOut(nil) }),
            ("ql close()", false, { ql().close() }),
            ("settled: controller.hide then previews.close", true, { controller.hide(); effects.previews.close() }),
            ("settled: orderOut twice", true, { ql().orderOut(nil); ql().orderOut(nil) }),
            ("settled: previews.close once", true, { effects.previews.close() }),
        ]
        for (name, settled, act) in scenarios {
            await reset()
            if settled { await openSettled() } else { await open() }
            report.append("{\(name)} before: \(state())")
            await act()
            await timeline(name)
        }
        controller.hide()
        try? FileManager.default.removeItem(at: url)
        XCTFail("QUICKLOOK PROBE\n" + report.joined(separator: "\n"))
    }
}
#endif
