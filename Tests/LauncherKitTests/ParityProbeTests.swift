import Foundation
import Testing

@testable import LauncherKit

/// Every recorded state of the Electron launcher against the native parts'
/// values: positions and sizes within 1 pt, radii within 0.5 pt, colours
/// under ΔE 2. (The Mac build puts the same checks beside each state's
/// side-by-side sheet.)
@Suite struct ParityProbeTests {
    static var states: [String] {
        let folder = Repo.root.appendingPathComponent("reference/shots")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasSuffix(".json") && $0 != "text-widths.json" }.map { String($0.dropLast(5)) }.sorted()
    }

    static func probes(_ state: String) throws -> ParityProbes {
        let url = Repo.root.appendingPathComponent("reference/shots/\(state).json")
        let shot = try RecordedShot.load(url)
        let form = try Self.form(state)
        return try ParityProbes(state: state, json: Data(contentsOf: url), shown: shot.shown, form: form?.view, errors: form?.errors ?? [:])
    }

    /// The form a state's fixture opens, and what is wrong with it once sent.
    static func form(_ state: String) throws -> (view: Contract.FormView, errors: [String: String])? {
        let url = Repo.root.appendingPathComponent("fixtures/\(state).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let object = try JSONDecoder().decode(JSONValue.self, from: data)
        guard let push = object.objectValue?["pushView"] else { return nil }
        let pushed: Contract.PushViewData = try push.decode()
        guard case .form(let form) = pushed.view else { return nil }
        var errors: [String: String] = [:]
        for key in object.objectValue?["submit"]?.objectValue?["errors"]?.objectValue?.keys ?? [] {
            errors[key] = object.objectValue?["submit"]?.objectValue?["errors"]?.objectValue?[key]?.stringValue
        }
        return (form, errors)
    }

    /// A form's rows lie where the page's do.
    @Test func aFormsRowsAreWhereThePagesAre() throws {
        let probes = try Self.probes("22-form")
        let tops = probes.checks.filter { $0.what == "top" }
        #expect(tops.count == 12)
        for check in tops { #expect(check.passes, "\(check.probe): Electron \(check.electron), native \(check.native)") }
    }

    @Test(arguments: states)
    func withinTolerance(_ state: String) throws {
        let probes = try Self.probes(state)
        for check in probes.failures {
            Issue.record("\(state) \(check.probe) \(check.what): Electron \(check.electron), native \(check.native) (\(check.difference) > \(check.tolerance))")
        }
    }

    /// The checks reach every part that has a probe.
    @Test func theChecksCoverTheParts() throws {
        let all = try Self.states.flatMap { try Self.probes($0).checks }
        let probes = Set(all.map { $0.probe.split(separator: "-").filter { Int($0) == nil }.joined(separator: "-") })
        for part in ["search-row", "glyph", "field", "heading", "row", "footer-actions", "keycap", "action-panel",
                     "action-row", "action-filter", "back", "view-filter", "form-label", "form-field", "pin", "said",
                     "access-title", "access-button", "access-note"] {
            #expect(probes.contains(part), "\(part) not checked")
        }
        #expect(all.contains { $0.kind == .radius })
        #expect(all.contains { $0.kind == .colour })
    }

    @Test func deltaE() {
        #expect(ParityProbes.deltaE(RGBA(1, 1, 1, 0.6), RGBA(1, 1, 1, 0.6)) == 0)
        #expect(ParityProbes.deltaE(RGBA(1, 1, 1, 1), RGBA(0, 0, 0, 1)) > 99)
        #expect(ParityProbes.parse("rgba(255, 255, 255, 0.6)") == RGBA(1, 1, 1, 0.6))
        #expect(ParityProbes.parse("rgb(46, 46, 46)") == RGBA(46.0 / 255, 46.0 / 255, 46.0 / 255, 1))
    }
}

@Suite struct SideBySideTests {
    @Test func laysImagesOutInARow() {
        let red = ParityImage(width: 2, height: 2, filledWith: (255, 0, 0, 255))
        let blue = ParityImage(width: 3, height: 1, filledWith: (0, 0, 255, 255))
        let sheet = ParityImage.sideBySide([red, blue], gap: 1, between: (0, 0, 0, 0))
        #expect(sheet.width == 6 && sheet.height == 2)
        #expect(sheet.pixel(x: 1, y: 1) == (255, 0, 0, 255))
        #expect(sheet.pixel(x: 2, y: 0) == (0, 0, 0, 0))
        #expect(sheet.pixel(x: 5, y: 0) == (0, 0, 255, 255))
        #expect(sheet.pixel(x: 5, y: 1) == (0, 0, 0, 0))
    }
}

/// Where text lands, measured in both renders: a mark half a point off is
/// within tolerance, a point and a half isn't.
struct InkProbeTests {
    static func image(markAt x: Int, _ y: Int) -> ParityImage {
        var image = ParityImage(width: 200, height: 100, filledWith: (40, 40, 40, 255))
        for row in y..<(y + 10) {
            for column in x..<(x + 30) {
                let i = (row * 200 + column) * 4
                image.pixels[i] = 255; image.pixels[i + 1] = 255; image.pixels[i + 2] = 255
            }
        }
        return image
    }

    @Test func theInkIsMeasuredInBoth() throws {
        let json = Data(#"{"probes":{"named":{"field":{"rect":{"x":10,"y":5,"w":80,"h":40}}}}}"#.utf8)
        let page = Self.image(markAt: 40, 30)
        let near = try ParityProbes.ink(electron: page, native: Self.image(markAt: 41, 30), json: json, scale: 2)
        #expect(near.map(\.what) == ["ink top", "ink left"])
        let allPass = near.allSatisfy { $0.passes }
        #expect(allPass)
        #expect(near[1].difference == 0.5)
        let off = try ParityProbes.ink(electron: page, native: Self.image(markAt: 40, 33), json: json, scale: 2)
        #expect(off[0].difference == 1.5)
        #expect(!off[0].passes)
        // Nothing drawn in one of them: no check.
        let empty = ParityImage(width: 200, height: 100, filledWith: (40, 40, 40, 255))
        let none = try ParityProbes.ink(electron: page, native: empty, json: json, scale: 2)
        #expect(none.isEmpty)
    }
}
