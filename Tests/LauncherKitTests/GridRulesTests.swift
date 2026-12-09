import Foundation
import Testing

@testable import LauncherKit

/// A grid view's rules, a list view's field and a form's own rules against
/// the reference's (golden/keys.json, from scripts/gen-golden-keys.mjs).
struct GridRulesGoldenTests {
    static func part(_ key: String) -> [String: Any] {
        PresentationGoldenTests.golden[key] as? [String: Any] ?? [:]
    }

    static func decode<T: Decodable>(_ any: Any, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: any, options: [.fragmentsAllowed]))
    }

    @Test func constantsAreTheReferences() {
        let grid = Self.part("grid")
        #expect(grid["pageRows"] as? Int == GridRules.pageRows)
        #expect(grid["maxColumns"] as? Int == GridRules.maxColumns)
    }

    @Test func gridMoves() {
        let cases = Self.part("grid")["moves"] as? [[String: Any]] ?? []
        #expect(cases.count > 700)
        for c in cases {
            let move = GridRules.move(
                key: c["key"] as! String, control: c["ctrl"] as! Bool, command: c["meta"] as! Bool,
                option: c["alt"] as! Bool, shift: c["shift"] as! Bool, sets: PresentationGoldenTests.sets(c["sets"]))
            #expect(move?.rawValue == c["move"] as? String, "\(c)")
        }
    }

    @Test func movedInGrid() throws {
        let grid = Self.part("grid")
        let layouts: [[Contract.GridSection]] = try Self.decode(grid["layouts"]!)
        let cases = grid["moved"] as? [[String: Any]] ?? []
        #expect(cases.count > 500)
        for c in cases {
            let to = GridRules.moved(
                layouts[c["layout"] as! Int], columns: c["columns"] as! Int, selectedId: c["selectedId"] as? String,
                move: GridRules.Move(rawValue: c["move"] as! String)!)
            #expect(to == c["to"] as? String, "\(c)")
        }
        for c in grid["selected"] as? [[String: Any]] ?? [] {
            let cell = GridRules.selected(layouts[c["layout"] as! Int], selectedId: c["selectedId"] as? String)
            #expect(cell?.id == c["id"] as? String, "\(c)")
        }
    }

    @Test func columnsAcross() {
        for c in Self.part("grid")["columns"] as? [[String: Any]] ?? [] {
            let n: Double
            switch c["n"] {
            case let number as NSNumber: n = number.doubleValue
            case "NaN" as String: n = .nan
            case "Infinity" as String: n = .infinity
            default: n = .nan  // not a number at all
            }
            #expect(GridRules.columns(n) == c["columns"] as? Int, "\(c)")
        }
    }

    @Test func theViewsKeys() throws {
        let grid = Self.part("grid")
        let keys: [Contract.GridKey] = try Self.decode(grid["keys"]!)
        let cases = grid["presses"] as? [[String: Any]] ?? []
        #expect(cases.count > 100)
        for c in cases {
            let press = GridRules.Press(
                key: c["key"] as! String, command: c["meta"] as! Bool, control: c["ctrl"] as! Bool,
                option: c["alt"] as! Bool, shift: c["shift"] as! Bool)
            #expect(GridRules.keyAction(press, keys: keys)?.rawValue == c["action"] as? String, "\(c)")
        }
    }

    @Test func aCellAsARow() throws {
        for c in Self.part("grid")["items"] as? [[String: Any]] ?? [] {
            let cell: Contract.GridCell = try Self.decode(c["cell"]!)
            let keys: [Contract.GridKey] = try Self.decode(c["keys"]!)
            let want: Contract.LauncherItem = try Self.decode(c["item"]!)
            #expect(GridRules.item(cell, keys: keys) == want, "\(c)")
        }
    }

    @Test func whichCellsDragOutAsTheirFiles() {
        let drags = Self.part("grid")["drags"] as? [[String: Any]] ?? []
        #expect(drags.count > 5)
        for c in drags { #expect(GridRules.dragsOut(id: c["id"] as! String) == c["drags"] as? Bool, "\(c)") }
    }

    @Test func aListViewsField() {
        let field = Self.part("listField")
        let asks = field["asks"] as? [[String: Any]] ?? []
        #expect(asks.count == 54)
        for c in asks {
            let asked = ListField.asksCore(
                opened: (c["query"] as? String, c["filter"] as? String), query: c["typed"] as! String,
                filter: c["chosen"] as? String, asked: c["asked"] as! Bool)
            #expect(asked == c["asks"] as? Bool, "\(c)")
        }
        for c in field["texts"] as? [[String: Any]] ?? [] {
            #expect(ListField.fieldText(c["text"] as! String) == c["shown"] as? String, "\(c)")
        }
    }

    @Test func aFormsOwnRules() throws {
        let rules = Self.part("formRules")
        for c in rules["forms"] as? [[String: Any]] ?? [] {
            let fields: [Contract.FormField] = try Self.decode(c["fields"]!)
            let values: Contract.FormValues = try Self.decode(c["values"]!)
            let kept: Contract.FormValues = try Self.decode(c["kept"]!)
            #expect(FormRules.valuesToKeep(fields, values) == kept, "\(c)")
            #expect(FormRules.isTickList(fields) == c["tickList"] as? Bool, "\(c)")
        }
        for c in rules["menus"] as? [[String: Any]] ?? [] {
            let notes = (c["options"] as! [[String: Any]]).map { $0["note"] as? String }
            #expect(notes.indices.map { FormRules.ruledAfter(notes, $0) } == c["ruled"] as? [Bool], "\(c)")
            #expect(FormRules.ruleCount(notes) == c["count"] as? Int, "\(c)")
        }
        let again = rules["again"] as? [[String: Any]] ?? []
        #expect(again.count == 96)
        for c in again {
            let press = GridRules.Press(
                key: c["key"] as! String, command: c["meta"] as! Bool, control: c["ctrl"] as! Bool,
                option: c["alt"] as! Bool, shift: c["shift"] as! Bool)
            #expect(FormRules.sendsAgain(press, asked: c["asked"] as! Bool) == c["sends"] as? Bool, "\(c)")
        }
        let hotkeys = rules["hotkeys"] as? [[String: Any]] ?? []
        #expect(hotkeys.count == 33)
        for c in hotkeys {
            let combo = (c["combo"] as? [String: Any]).map { Contract.ComboShown(shift: $0["shift"] as! Bool) }
            let label = HotkeyCombo.label(c["accelerator"] as! String, combo: combo)
            let want = c["label"] as! [String: Any]
            #expect(label.shown == want["shown"] as? String, "\(c)")
            #expect(label.spoken == want["spoken"] as? String, "\(c)")
        }
    }
}

struct ShowPicturesGoldenTests {
    @Test func whichPicturesAreForThisShow() {
        let pictures = GridRulesGoldenTests.part("pictures")
        let shows = pictures["shows"] as? [[String: Any]] ?? []
        #expect(shows.count == 10)
        for c in shows {
            #expect(ShowPictures.forThisShow(c["key"] as! String) == c["forThisShow"] as? Bool, "\(c)")
        }
        for c in pictures["answers"] as? [[String: Any]] ?? [] {
            let sorted = ShowPictures.sort(c["batch"] as! [String], c["answer"] as! [String: String])
            let want = c["sorted"] as! [String: [String]]
            #expect(sorted.found == want["found"], "\(c)")
            #expect(sorted.again == want["again"], "\(c)")
            #expect(sorted.none == want["none"], "\(c)")
        }
    }
}
