import Foundation
import Testing

@testable import LauncherKit

/// The presentation rules against the reference's own (golden/keys.json,
/// from scripts/gen-golden-keys.mjs): each rule over its inputs, and every
/// key sequence step by step.
struct PresentationGoldenTests {
    nonisolated(unsafe) static let golden: [String: Any] = {
        (try? Fixtures.json("golden/keys.json")) as? [String: Any] ?? [:]
    }()

    static func list(_ key: String) -> [[String: Any]] { golden[key] as? [[String: Any]] ?? [] }

    static let rows: [String: Item] = {
        let table = golden["rows"] as? [String: [String: Any]] ?? [:]
        return table.mapValues { row in
            Item(
                id: row["id"] as! String, source: row["source"] as! String, title: row["id"] as! String,
                actions: row["actions"] as! [String])
        }
    }()

    @Test func constantsAreTheReferences() {
        let constants = Self.golden["constants"] as? [String: Any] ?? [:]
        #expect(constants["commandHoldMs"] as? Double == CommandHold.holdMs)
        #expect(constants["confirmMs"] as? Int == ConfirmWindow.defaultMs)
        #expect(constants["confirmTimes"] as? [Int] == ConfirmWindow.choices)
        #expect(constants["undoKeyMs"] as? Double == KeyRules.undoKeyMs)
    }

    @Test func escapeSteps() {
        let cases = Self.list("escape")
        #expect(cases.count == 16)
        for c in cases {
            let step = KeyRules.escapeStep(
                panel: c["panel"] as! Bool, view: c["view"] as! Bool, text: c["text"] as! String,
                closes: c["key"] as? String == "close")
            #expect(step.rawValue == c["step"] as? String, "\(c)")
        }
    }

    /// ⇥ fills as the reference does; where the reference holds a file (a
    /// tool's), the native launcher stays.
    @Test func tabSteps() {
        for c in Self.list("tab") {
            let step = KeyRules.tabStep(shift: c["shift"] as! Bool, actions: c["actions"] as? [String])
            let reference = c["step"] as! String
            #expect(step.rawValue == (reference == "hold" ? "stay" : reference), "\(c)")
            if reference == "hold" { #expect(c["row"] as? String == "report" || c["row"] as? String == "notes") }
        }
    }

    @Test func recallSteps() {
        let cases = Self.list("recall")
        #expect(cases.count > 10)
        for c in cases {
            let at = c["at"] as? Int
            let got = Recall.step(past: c["past"] as! [String], at: at, step: c["step"] as! Int)
            if let result = c["result"] as? [String: Any] {
                #expect(got?.at == result["at"] as? Int, "\(c)")
                #expect(got?.text == result["text"] as? String, "\(c)")
            } else {
                #expect(got == nil, "\(c)")
            }
        }
        for c in Self.list("starts") {
            #expect(
                Recall.starts(query: c["query"] as! String, selected: c["selected"] as! Int, view: c["view"] as! Bool)
                    == c["starts"] as? Bool, "\(c)")
        }
    }

    static func sets(_ value: Any?) -> Contract.MoveKeys {
        let sets = value as? [String: Any] ?? [:]
        return Contract.MoveKeys(ctrlNP: sets["ctrlNP"] as? Bool ?? true, ctrlJK: sets["ctrlJK"] as? Bool ?? false)
    }

    /// ↑/↓, the page keys and the sets of ⌃ keys that are on move; with
    /// another modifier, or their set off, they don't.
    @Test func moveKeys() {
        let cases = Self.list("moves")
        #expect(cases.count > 600)
        for c in cases {
            let move = KeyRules.move(
                key: c["key"] as! String, control: c["ctrl"] as! Bool, command: c["meta"] as! Bool,
                option: c["alt"] as! Bool, shift: c["shift"] as! Bool, sets: Self.sets(c["sets"]))
            #expect(move?.rawValue == c["move"] as? String, "\(c)")
        }
        let constants = Self.golden["constants"] as? [String: Any] ?? [:]
        #expect(constants["pageRows"] as? Int == KeyRules.pageRows)
        #expect(Self.sets(constants["defaultMoveKeys"]) == KeyRules.defaultMoveKeys)
    }

    @Test func movedRows() {
        for c in Self.list("moved") {
            let index = KeyRules.movedIndex(
                KeyRules.Move(rawValue: c["move"] as! String)!, selected: c["selected"] as! Int, count: c["count"] as! Int)
            #expect(index == c["index"] as? Int, "\(c)")
        }
    }

    @Test func whoseUndoKey() {
        let cases = Self.list("undo")
        #expect(cases.count == 70)
        for c in cases {
            let launchers = KeyRules.undoes(
                query: c["typed"] as! Bool ? "a" : "", msSinceEdit: c["sinceEditMs"] as! Double,
                msSinceHide: c["sinceHideMs"] as? Double)
            #expect(launchers == c["launchers"] as? Bool, "\(c)")
        }
    }

    @Test func rowNumbers() {
        for c in Self.list("rowShortcut") {
            #expect(KeyRules.rowShortcut(c["index"] as! Int) == c["key"] as? String)
        }
        for c in Self.list("rowOfKey") {
            #expect(KeyRules.rowOfKey(c["key"] as! String) == c["row"] as? Int)
        }
    }

    /// Every sequence, step by step: what is shown and what is asked of the
    /// core.
    @Test func sequences() {
        let sequences = Self.list("sequences")
        #expect(sequences.count >= 60)
        var steps = 0
        for sequence in sequences {
            let name = sequence["name"] as! String
            let inputs = sequence["steps"] as! [[String: Any]]
            let states = sequence["states"] as! [[String: Any]]
            var player = Player()
            for (index, (step, want)) in zip(inputs, states).enumerated() {
                let intents = player.apply(step)
                steps += 1
                let got = player.state(intents)
                if !Self.same(got, want) {
                    Issue.record("\(name), step \(index) \(step): got \(got), want \(want)")
                    break
                }
            }
        }
        #expect(steps > 900)
    }

    static func same(_ a: [String: Any], _ b: [String: Any]) -> Bool {
        let options: JSONSerialization.WritingOptions = [.sortedKeys]
        guard let x = try? JSONSerialization.data(withJSONObject: a, options: options),
              let y = try? JSONSerialization.data(withJSONObject: b, options: options)
        else { return false }
        return x == y
    }

    /// Plays golden steps into a `Presentation`, on a clock that moves only
    /// when told, as the generator's page does.
    struct Player {
        var p = Presentation()
        var now = 1_000_000.0
        var lastRun: String?

        mutating func apply(_ step: [String: Any]) -> [Presentation.Intent] {
            var intents: [Presentation.Intent] = []
            if let names = step["rows"] as? [String] {
                p.rowsArrived(names.map { PresentationGoldenTests.rows[$0]! })
            } else if let text = step["type"] as? String {
                intents = p.key(.other, at: now)
                intents += p.edited(text, at: now)
            } else if let key = step["key"] as? String {
                intents = p.key(Self.key(key, step, sets: p.moveKeys), isRepeat: step["repeat"] as? Bool ?? false, at: now)
            } else if step["up"] != nil {
                p.commandUp()
            } else if let ms = step["wait"] as? Double {
                now += ms
                p.tick(at: now)
            } else if let answer = step["answer"] as? [String: Any] {
                // An answer with no run before asks for nothing.
                p.runAnswered(
                    action: lastRun ?? "", confirm: lastRun != nil && answer["confirm"] as! Bool,
                    hid: answer["hid"] as? Bool ?? false, at: now)
            } else if let open = step["panel"] as? Bool {
                p.actionsShown(open)
            } else if let view = step["view"] as? String {
                if view == "push" { p.viewPushed() } else { p.viewPopped() }
            } else if step["blur"] != nil {
                p.blurred()
            } else if let shown = step["shown"] as? [String: Any] {
                p.shown(
                    past: shown["past"] as! [String], confirmMs: shown["confirmMs"] as! Int,
                    moveKeys: PresentationGoldenTests.sets(shown["moveKeys"]),
                    escapeCloses: shown["escapeKey"] as? String == "close")
            } else if step["hide"] != nil {
                p.hidden()
            }
            for case .run(let id, let action, let secondary) in intents {
                let item = PresentationGoldenTests.rows.values.first { $0.id == id }
                lastRun = action ?? (secondary ? "secondary" : item?.actions.first)
            }
            return intents
        }

        /// The key as the panel hands it over: a move by the rules
        /// (`KeyRules.move`), else by its name.
        static func key(_ key: String, _ step: [String: Any], sets: Contract.MoveKeys) -> Presentation.Key {
            let meta = step["meta"] as? Bool ?? false
            let ctrl = step["ctrl"] as? Bool ?? false
            let shift = step["shift"] as? Bool ?? false
            if let move = KeyRules.move(key: key, control: ctrl, command: meta, option: false, shift: shift, sets: sets) {
                if move.lineStep == 0 { return .page(move == .pageDown ? 1 : -1) }
                return ctrl ? .controlMove(move.lineStep) : .move(move.lineStep)
            }
            switch key {
            case "Enter": return .enter(command: meta)
            case "Tab": return .tab(shift: shift)
            case "Escape": return .escape
            case "Meta": return .commandAlone
            default: return meta && !ctrl ? .command(key, shift: shift) : .other
            }
        }

        func state(_ intents: [Presentation.Intent]) -> [String: Any] {
            [
                "query": p.query,
                "selected": p.selected,
                "selectedId": p.selectedItem?.id ?? NSNull(),
                "numbers": p.numbers,
                "recall": p.recall ?? NSNull(),
                "panel": p.panel,
                "views": p.views,
                "confirming": p.confirming(at: now) ?? NSNull(),
                "intents": intents.map(Self.json),
            ]
        }

        static func json(_ intent: Presentation.Intent) -> [String: Any] {
            switch intent {
            case .search(let text): ["search": text]
            case .run(let id, let action, let secondary): ["run": id, "action": action ?? NSNull(), "secondary": secondary]
            case .searched(let text): ["searched": text]
            case .openActions(let id): ["openActions": id]
            case .closeActions: ["closeActions": true]
            case .back: ["back": true]
            case .hide: ["hide": true]
            case .undo: ["undo": true]
            case .keys: ["keys": true]
            }
        }
    }
}

/// The rules on their own, where the goldens don't reach.
struct PresentationRuleTests {
    @Test func commandHoldTimes() {
        var hold = CommandHold()
        hold.down(isCommand: true, at: 0)
        #expect(hold.due == 300)
        let early = hold.tick(at: 299)
        let due = hold.tick(at: 300)
        #expect(!early && due && hold.showing)
        let away = hold.up(isCommand: true)
        #expect(away && !hold.showing)
    }

    @Test func confirmWindowTakesOnlyItsChoices() {
        var window = ConfirmWindow(ms: 3000)
        #expect(window.ms == 2000)
        window.take(ms: 5000)
        #expect(window.ms == 5000)
        window.ask("trash", at: 10)
        #expect(window.endsAt == 5010)
        #expect(window.waitingAction(at: 5009) == "trash")
        #expect(window.waitingAction(at: 5010) == nil)
    }

    /// A later part of an answer, with rows above the one chosen, leaves it
    /// chosen; with none chosen, the first row is selected.
    @Test func selectionByItem() {
        let a = Item(id: "a", source: "app", title: "A")
        let b = Item(id: "b", source: "app", title: "B")
        let c = Item(id: "c", source: "file", title: "C")
        var selection = Selection()
        #expect(selection.index(in: [a, b]) == 0)
        selection.keyPressed(rows: [a, b])
        #expect(selection.chosen == "a")
        #expect(selection.index(in: [c, b, a]) == 2)
        selection.select(1, in: [c, b, a])
        #expect(selection.chosen == "b")
        selection.toFirst()
        #expect(selection.index(in: [c, b, a]) == 0)
        selection.reset()
        #expect(!selection.pressed)
    }
}
