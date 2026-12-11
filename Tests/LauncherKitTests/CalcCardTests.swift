import Foundation
import Testing

@testable import LauncherKit

/// A calculation drawn as a card, against the Electron launcher's own
/// calcSpans.ts (`cardOf`, `cardLabel`, `cardTextSize`, in golden/keys.json),
/// and the list's measures with one in it.
@Suite struct CalcCardTests {
    static func spans(_ value: Any?) -> [Item.Calc.Span]? {
        (value as? [[String: Any]])?.map { Item.Calc.Span(text: $0["text"] as! String, kind: $0["kind"] as! String) }
    }

    @Test func cardsAsTheReferenceReadsThem() throws {
        let cases = PresentationGoldenTests.list("calcCards")
        #expect(cases.count == 19)
        for c in cases {
            let raw = c["card"] as? [String: Any]
            let card = raw.map { raw in
                Item.Calc.Card(
                    left: Self.spans(raw["left"]) ?? [], right: Self.spans(raw["right"]) ?? [],
                    leftName: raw["leftName"] as? String, rightName: raw["rightName"] as? String)
            }
            let item = Item(
                id: "calc:answer", source: "calc", title: c["title"] as! String, subtitle: c["subtitle"] as? String,
                calc: Item.Calc(card: card), actions: ["copy-result"])
            let got = CalcCardLook.card(of: item)
            guard let want = c["want"] as? [String: Any] else {
                #expect(got == nil, "\(c)")
                continue
            }
            #expect(got?.left == Self.spans(want["left"]), "\(c)")
            #expect(got?.right == Self.spans(want["right"]), "\(c)")
            #expect(got?.leftName == want["leftName"] as? String, "\(c)")
            #expect(got?.rightName == want["rightName"] as? String, "\(c)")
            #expect(got.map(CalcCardLook.label) == c["label"] as? String, "\(c)")
        }
    }

    @Test func textShrinksAsTheReferenceDoes() {
        let cases = PresentationGoldenTests.list("cardSizes")
        #expect(cases.count == 8)
        for c in cases {
            let size = CalcCardLook.textSize([Item.Calc.Span(text: c["text"] as! String, kind: "number")])
            #expect(size.rawValue == c["size"] as? String, "\(c)")
        }
    }

    static let feet = Item(
        id: "calc:answer", source: "calc", title: "1.8288 m", subtitle: "6 ft to meter",
        calc: Item.Calc(
            title: [.init(text: "1.8288", kind: "number"), .init(text: " ", kind: "text"), .init(text: "m", kind: "unit")],
            card: Item.Calc.Card(
                left: [
                    .init(text: "6", kind: "number"), .init(text: " ", kind: "text"), .init(text: "ft", kind: "unit"),
                    .init(text: " ", kind: "text"), .init(text: "to", kind: "connector"), .init(text: " ", kind: "text"),
                    .init(text: "meter", kind: "unit"),
                ],
                right: [.init(text: "1.8288", kind: "number"), .init(text: " ", kind: "text"), .init(text: "m", kind: "unit")],
                leftName: "Feet", rightName: "Meters")),
        actions: ["copy-result", "copy-expression"])

    /// Units in the ink colour, the connector soft, operators in theirs.
    @Test func aCardsColours() {
        #expect(["number", "text", "unit", "operator", "connector", "colour"].map(CalcCardLook.colour)
            == [.line, .line, .line, .operator, .connector, .line])
        // A row's line colours a connector soft and keeps units in theirs.
        let line = RowLook.spans(of: "6 ft to meter", parts: Self.feet.calc?.card?.left)
        #expect(line?.map(\.colour) == [.line, .line, .unit, .line, .connector, .line, .unit])
    }

    /// One element, read as the card, with what ↵ does and its place.
    @Test func readAsOne() {
        let speech = RowSpeech(item: Self.feet, index: 0, count: 3)
        #expect(speech.label == "6 Feet to meter equals 1.8288 Meters")
        #expect(speech.value == "1 of 3")
        #expect(speech.hint == "Copy Answer")
        let plain = Item(id: "calc:answer", source: "calc", title: "4", subtitle: "2 + 2", actions: ["copy-result"])
        #expect(RowSpeech(item: plain, index: 0, count: 1).label == "4")
    }

    /// The card's row is taller, and the list's measures and scrolling know it.
    @Test func theListKnowsItsHeight() {
        let other = Item(id: "app:x", source: "app", title: "X")
        let geometry = PanelLayout.geometry([ResultSection(heading: "", items: [Self.feet, other])])
        #expect(PanelLayout.cardRow == 112)
        #expect(geometry.rows == [0...112, 112...150])
        #expect(geometry.height == 150 + PanelLayout.listBottom)
        let answer = Item(id: "calc:answer", source: "calc", title: "4", subtitle: "2 + 2")
        #expect(PanelLayout.geometry([ResultSection(heading: "", items: [answer])]).rows == [0...56])
    }
}
