import Foundation
import Testing

@testable import LauncherKit

/// Overlays' rules against the reference's (golden/keys.json, from
/// scripts/gen-golden-keys.mjs).
struct OverlayRulesGoldenTests {
    static var part: [String: Any] { GridRulesGoldenTests.part("overlays") }

    /// A value as JSON objects, to compare with the golden's.
    static func object<T: Encodable>(_ value: T) throws -> NSObject {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as! NSObject
    }

    static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (let a as NSObject, let b as NSObject): return a.isEqual(b)
        default: return false
        }
    }

    static func rect(_ any: Any?) -> OverlayRules.Rect {
        let r = any as! [String: Double]
        return OverlayRules.Rect(x: r["x"]!, y: r["y"]!, width: r["width"]!, height: r["height"]!)
    }

    static func rectObject(_ r: OverlayRules.Rect) -> NSObject {
        ["x": r.x, "y": r.y, "width": r.width, "height": r.height] as NSDictionary
    }

    @Test func whatAnOverlayMayBeAndWhereItGoes() throws {
        let views = Self.part["views"] as? [[String: Any]] ?? []
        #expect(views.count == 34)
        let area = OverlayRules.Rect(x: 0, y: 25, width: 1440, height: 875)
        let pointers = [
            OverlayRules.Point(x: 700, y: 400), OverlayRules.Point(x: 1430, y: 890), OverlayRules.Point(x: -5, y: 30),
        ]
        for c in views {
            let offered = try? GridRulesGoldenTests.decode(c["data"]!, as: Contract.OverlayView.self)
            let view = offered.flatMap(OverlayRules.overlay)
            let id = (c["data"] as? [String: Any])?["id"] ?? ""
            guard let expected = c["view"] as? NSObject, !(expected is NSNull) else {
                #expect(view == nil, "\(id)")
                continue
            }
            guard let view else {
                Issue.record("\(id) refused")
                continue
            }
            #expect(Self.same(try Self.object(view), expected), "\(id)")
            #expect(OverlayRules.kind(view).rawValue == c["kind"] as? String, "\(id)")
            #expect(OverlayRules.isPickList(view) == c["pick"] as? Bool, "\(id)")
            let anchor = OverlayRules.anchor(view.place, pointer: pointers[0])
            #expect(c["anchor"] as? [String: Double] == ["x": anchor.x, "y": anchor.y], "\(id)")
            let bounds = pointers.map { Self.rectObject(OverlayRules.bounds(view, pointer: $0, area: area)) }
            #expect(Self.same(bounds as NSArray, c["bounds"]), "\(id)")
            for p in c["presses"] as? [[String: Any]] ?? [] {
                let itemId = p["itemId"] as? String
                // A press with something not an id never names a row.
                if p["itemId"] is NSNumber {
                    #expect(p["press"] as? String == "none")
                    continue
                }
                let press = OverlayRules.press(view, itemId: itemId)
                let told: Any = press.map { $0.map { $0 as Any } ?? NSNull() } ?? "none"
                #expect(String(describing: told) == String(describing: p["press"]!), "\(id) \(String(describing: itemId)) \(told)")
            }
            for i in c["inputs"] as? [[String: Any]] ?? [] {
                let told = (try? GridRulesGoldenTests.decode(i["input"]!, as: Contract.GridInput.self))
                    .flatMap { OverlayRules.input(view, $0) }
                let expected = i["told"] as? NSObject
                if expected == nil || expected is NSNull {
                    #expect(told == nil, "\(id) \(i)")
                } else {
                    #expect(Self.same(try told.map(Self.object), expected), "\(id) \(i)")
                }
            }
        }
    }

    @Test func gridKeysLabelsAndCells() throws {
        for c in Self.part["keys"] as? [[String: Any]] ?? [] {
            let input = OverlayRules.gridKey(c["key"] as! String, shift: c["shift"] as! Bool)
            let expected = c["input"] as? NSObject
            if expected == nil || expected is NSNull {
                #expect(input == nil, "\(c)")
            } else {
                #expect(Self.same(try input.map(Self.object), expected), "\(c)")
            }
        }
        for c in Self.part["labels"] as? [[String: Any]] ?? [] {
            let content = try GridRulesGoldenTests.decode(c["content"]!, as: Contract.OverlayContent.self)
            guard case .grid(let grid) = content else {
                Issue.record("not a grid")
                continue
            }
            #expect(OverlayRules.coverLabel(grid) == c["label"] as? String)
        }
        let cells = Self.part["cells"] as? [[String: Any]] ?? []
        #expect(cells.count == 6)
        for c in cells {
            let p = c["point"] as! [String: Double]
            let cell = OverlayRules.cell(
                at: OverlayRules.Point(x: p["x"]!, y: p["y"]!),
                in: OverlayRules.Rect(x: 0, y: 0, width: 800, height: 600), columns: 6, rows: 4)
            #expect(c["cell"] as? [String: Int] == ["column": cell.column, "row": cell.row], "\(c)")
        }
    }

    @Test func aLocksCountDownAndAListsRowsInWords() {
        let times = Self.part["lockTimes"] as? [[String: Any]] ?? []
        #expect(times.count == 10)
        for c in times {
            let until = c["until"] as! Double, now = c["now"] as! Double
            #expect(OverlayRules.lockLeft(until: until, now: now) == c["left"] as? String, "\(c)")
            #expect(OverlayRules.lockLeftLabel(until: until, now: now) == c["label"] as? String, "\(c)")
        }
        for c in Self.part["rowLabels"] as? [[String: Any]] ?? [] {
            #expect(OverlayRules.rowLabel(title: c["title"] as! String, detail: c["detail"] as? String) == c["label"] as? String)
        }
    }
}
