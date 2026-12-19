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

    /// ⇥ fills as the reference does; where the reference holds a file, the
    /// native launcher holds it when the core's footer for the row offers
    /// ⇥ (the files, here), and stays otherwise.
    @Test func tabSteps() {
        for c in Self.list("tab") {
            let reference = c["step"] as! String
            let file = c["row"] as? String == "report" || c["row"] as? String == "notes"
            if reference == "hold" { #expect(file) }
            let actions = c["actions"] as? [String]
            let shift = c["shift"] as! Bool
            #expect(KeyRules.tabStep(shift: shift, actions: actions, holds: file).rawValue == reference, "\(c)")
            #expect(KeyRules.tabStep(shift: shift, actions: actions).rawValue == (reference == "hold" ? "stay" : reference), "\(c)")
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

    /// The ⌘K menu's keys against menuKeys.ts, from every place the menu
    /// can be, with and without a row that holds a menu of its own.
    @Test func actionMenuKeys() {
        func action(_ raw: [String: Any]) -> ActionsShown.Action {
            ActionsShown.Action(
                id: raw["id"] as! String, title: raw["title"] as! String, destructive: raw["destructive"] as? Bool,
                toolId: raw["toolId"] as? String,
                submenu: (raw["submenu"] as? [[String: Any]])?.map(action))
        }
        let lists = (Self.golden["menuLists"] as? [String: [[String: Any]]] ?? [:]).mapValues { $0.map(action) }
        #expect(lists.count == 3)
        let keys: [String: MenuKeyEffect.Key] = [
            "down": .down, "up": .up, "right": .right, "left": .left, "enter": .enter, "escape": .escape,
            "tab": .tab, "k": .character("k"),
        ]
        func state(_ raw: Any?) -> ActionMenuState {
            let raw = raw as! [String: Any]
            return ActionMenuState(selected: raw["selected"] as! Int, open: raw["open"] as! Bool, sub: raw["sub"] as! Int)
        }
        let cases = Self.list("menu")
        #expect(cases.count > 200)
        for c in cases {
            let effect = MenuKeyEffect.of(
                keys[c["key"] as! String]!, command: c["command"] as! Bool, modified: c["modified"] as! Bool,
                state: state(c["state"]), rows: lists[c["list"] as! String]!)
            guard let want = c["want"] as? [String: Any] else {
                #expect(effect == nil, "\(c)")
                continue
            }
            switch want["kind"] as! String {
            case "close": #expect(effect == .close, "\(c)")
            case "stay": #expect(effect == .stay, "\(c)")
            default:
                guard case .step(let next, let run)? = effect else {
                    Issue.record("\(c)")
                    continue
                }
                #expect(next == state(want["state"]), "\(c)")
                let ran = want["run"] as? [String: Any]
                #expect(run?.id == ran?["id"] as? String, "\(c)")
                #expect(run?.toolId == ran?["toolId"] as? String, "\(c)")
            }
        }
    }

    /// A calculation's coloured parts and its swatch, against calcSpans.ts
    /// and swatch.ts.
    @Test func calcPartsAndSwatches() throws {
        let art = try Art(contentsOf: Repo.root.appendingPathComponent("Sources/LauncherApp/Resources/art.json"))
        let colours: [String: RowLook.SpanColour] = [
            "number": .line, "text": .line, "unit": .unit, "operator": .operator, "connector": .connector,
        ]
        let spans = Self.list("calcSpans")
        #expect(spans.count == 10)
        for c in spans {
            let parts = (c["parts"] as? [[String: String]])?.map { Item.Calc.Span(text: $0["text"]!, kind: $0["kind"]!) }
            let got = RowLook.spans(of: c["line"] as! String, parts: parts)
            guard let want = c["want"] as? [[String: String]] else {
                #expect(got == nil, "\(c)")
                continue
            }
            #expect(got?.map(\.text) == want.map { $0["text"]! }, "\(c)")
            #expect(got?.map(\.colour) == want.map { colours[$0["kind"]!]! }, "\(c)")
        }
        let swatches = Self.list("swatches")
        #expect(swatches.count == 10)
        for c in swatches {
            let item = Item(id: "calc:answer", source: "calc", title: "", calc: Item.Calc(swatch: c["swatch"] as? [String]))
            let got = RowLook.swatch(of: item)
            let want = c["want"] as? [String: String]
            #expect(got?.ground == want?["ground"], "\(c)")
            #expect(got?.text == want?["text"], "\(c)")
            if want != nil {
                #expect(RowLook.picture(for: item, art: art) == .swatch(ground: got!.ground, text: got!.text))
            }
        }
    }

    /// The walkthrough's rules against walkthrough.ts.
    @Test func walkthroughRules() {
        let places = Self.list("walkPlaces")
        #expect(places.count == 16)
        for c in places {
            let place = WalkRules.place(step: c["step"] as? String, view: c["view"] as! Bool, held: c["held"] as! Bool)
            #expect(place?.rawValue == c["place"] as? String, "\(c)")
        }
        let page = Self.list("walkPageKeys")
        #expect(page.count == 64)
        for c in page {
            let step = WalkRules.pageKey(
                key: c["key"] as! String, plain: c["plain"] as! Bool, isRepeat: c["repeat"] as! Bool,
                recording: c["recording"] as! Bool, onButton: c["onButton"] as! Bool)
            #expect(step?.rawValue == c["step"] as? String, "\(c)")
        }
        let card = Self.list("walkCardKeys")
        #expect(card.count == 40)
        for c in card {
            let step = WalkRules.cardKey(
                key: c["key"] as! String, command: c["metaKey"] as! Bool, control: c["ctrlKey"] as! Bool,
                option: c["altKey"] as! Bool)
            #expect(step?.rawValue == c["step"] as? String, "\(c)")
        }
        let refused = Self.golden["walkRefused"] as? [String: Any]
        #expect(WalkRules.refused("Alt+Space", stillWorks: "Control+Space") == refused?["note"] as? String)
    }

    /// The Launcher Keys page: with every row, the reference's own page;
    /// as this launcher shows it, without the keys it doesn't answer.
    @Test func launcherKeysPage() throws {
        let views = Self.list("keysViews")
        #expect(views.count >= 3)
        for c in views {
            let sets = Self.sets(c["sets"])
            let want = c["view"] as! [String: Any]
            let view = LauncherKeys.view(sets: sets, all: true)
            #expect(view.title == want["title"] as? String)
            #expect(view.markdown == want["markdown"] as? String)
            let facts = want["metadata"] as! [[String: String]]
            #expect(view.metadata?.map(\.label) == facts.map { $0["label"]! })
            #expect(view.metadata?.map(\.value) == facts.map { $0["value"]! })
            let here = LauncherKeys.view(sets: sets)
            #expect(!here.markdown.contains("⌘⇧O"))
            #expect(here.markdown.contains("**⌘/** Shows this list"))
            #expect(here.markdown.contains("## Moving"))
            #expect(!here.markdown.contains("## Runs\n\n\n"))
        }
        let ids = Set(LauncherKeysTable.rows.map(\.id))
        #expect(LauncherKeys.notHere.isSubset(of: ids))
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
            case .hold(let id, _): ["hold": id]
            }
        }
    }
}

/// The rules on their own, where the goldens don't reach.
struct PresentationRuleTests {
    /// ↑ with nothing typed: round the rows, but on the first row it is for
    /// the searches kept, and with none it stays there.
    @Test func upOnTheFirstRowWithNoSearchStays() {
        #expect(Recall.lineMoved(selected: 0, step: -1, count: 5, recalls: true) == nil)
        #expect(Recall.lineMoved(selected: 0, step: -1, count: 5, recalls: false) == 4)
        #expect(Recall.lineMoved(selected: 4, step: 1, count: 5, recalls: false) == 0)
        #expect(Recall.lineMoved(selected: 3, step: -1, count: 5, recalls: false) == 2)
        #expect(Recall.lineMoved(selected: 0, step: 1, count: 5, recalls: true) == 1)
        #expect(Recall.lineMoved(selected: 0, step: -1, count: 0, recalls: false) == nil)

        let rows = (0..<4).map { Item(id: "r\($0)", source: "app", title: "R\($0)") }
        // No search kept: ↑ on the first row stays, by the arrow or by ⌃P.
        for key in [Presentation.Key.move(-1), .controlMove(-1)] {
            var p = Presentation()
            p.shown(past: [], confirmMs: 2000)
            p.rowsArrived(rows)
            #expect(p.key(key, at: 0).isEmpty)
            #expect(p.selected == 0 && p.query.isEmpty, "\(key)")
        }
        // With something typed, ↑ on the first row goes round as before.
        var typed = Presentation()
        typed.shown(past: [], confirmMs: 2000)
        _ = typed.edited("r", at: 0)
        typed.rowsArrived(rows)
        _ = typed.key(.move(-1), at: 1)
        #expect(typed.selected == 3)
    }

    /// ↑ and ↓ a row at a time, as the reference's own rule has them
    /// (`screenRows.ts`'s `lineMoved` and its tests).
    @Test func aRowAtATimeIsTheReferencesRule() {
        /// Where ↑ (-1) or ↓ (1) goes with nothing typed and nothing over
        /// the list, as the search field asks.
        func moved(_ selected: Int, _ step: Int, count: Int = 4) -> Int? {
            let recalls = step < 0 && Recall.starts(query: "", selected: max(selected, 0), view: false)
            return Recall.lineMoved(selected: selected, step: step, count: count, recalls: recalls)
        }
        // ↑ on the first row with no search to bring back stays there,
        // however long the list.
        #expect(moved(0, -1) == nil)
        #expect(moved(0, -1, count: 232) == nil)
        // Round from one end to the other elsewhere.
        #expect(moved(3, 1) == 0)
        #expect(moved(2, -1) == 1)
        #expect(moved(0, 1) == 1)
        // Typed, or with something over the list, ↑ is not for the
        // searches, and the first row goes round to the last as before.
        #expect(Recall.lineMoved(selected: 0, step: -1, count: 4, recalls: false) == 3)
        // With no row selected, ↓ to the first and ↑ to the last.
        #expect(moved(-1, 1) == 0)
        #expect(moved(-1, -1) == 3)
        // With no rows, or no step, stays.
        #expect(moved(0, 1, count: 0) == nil)
        #expect(moved(-1, -1, count: 0) == nil)
        #expect(moved(1, 0) == nil)
    }

    /// ↑ held on the first row of a long list, nothing typed and no search
    /// kept: every repeat stays on the first row, and nothing is asked of
    /// the core; ↓ and then ↑ still move.
    @Test func upHeldOnTheFirstRowOfALongListNeverGoesRound() {
        let rows = (0..<232).map { Item(id: "r\($0)", source: "app", title: "R\($0)") }
        var p = Presentation()
        p.shown(past: [], confirmMs: 2000)
        p.rowsArrived(rows)
        for press in 0..<5 {
            #expect(p.key(.move(-1), at: Double(press)).isEmpty)
            #expect(p.selected == 0 && p.query.isEmpty)
        }
        _ = p.key(.move(1), at: 6)
        #expect(p.selected == 1)
        _ = p.key(.move(-1), at: 7)
        #expect(p.selected == 0)
        _ = p.key(.move(-1), at: 8)
        #expect(p.selected == 0)
        // ↓ from the last row still goes round to the first.
        _ = p.key(.page(1), at: 9)
        while p.selected < rows.count - 1 { _ = p.key(.move(1), at: 10) }
        _ = p.key(.move(1), at: 11)
        #expect(p.selected == 0)
    }

    /// ↑ in the empty field brings the last search back only from the first
    /// row: from the core's starting row further down (a run just finished
    /// above it), it moves up to the rows above first.
    @Test func upFromAStartingRowFurtherDownMovesUpFirst() {
        let rows = (0..<4).map { Item(id: "r\($0)", source: "app", title: "R\($0)") }
        var p = Presentation()
        p.shown(past: ["safari"], confirmMs: 2000)
        p.rowsArrived(rows, first: "r2")
        #expect(p.selected == 2)
        #expect(p.key(.move(-1), at: 0).isEmpty)
        #expect(p.selected == 1 && p.query.isEmpty)
        #expect(p.key(.move(-1), at: 1).isEmpty)
        #expect(p.selected == 0 && p.query.isEmpty)
        #expect(p.key(.move(-1), at: 2) == [.search("safari")])
        #expect(p.query == "safari")
    }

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
