#if canImport(AppKit)
import AppKit
import LauncherKit

/// The rows as VoiceOver has them: a list ("Results") whose own children
/// are the rows, each a row of the list that says whether it is selected
/// and where it is, with the sections' headings between them. Made of
/// AppKit's elements rather than SwiftUI's, which can make a row only a
/// button or text: VoiceOver said neither "selected" nor its place for
/// those. The drawn rows say nothing themselves (`ResultRows` hides them).
///
/// Every row of the answer is here, built or not as a view, and only when
/// an assistive app asks: nothing is made for an answer nobody reads.
final class ResultsListElement: NSAccessibilityElement {
    weak var view: ResultScrollView?
    /// The children made, and the drawn state they were made for.
    private var made: [NSAccessibilityElement] = []
    private var madeFor = -1

    @MainActor
    init(view: ResultScrollView) {
        self.view = view
        super.init()
        setAccessibilityParent(view)
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Results")
        setAccessibilityOrientation(.vertical)
    }

    /// The rows and headings for what is drawn now, made again only as it
    /// changes.
    @MainActor
    func children() -> [NSAccessibilityElement] {
        guard let view, let model = view.model else { return [] }
        if madeFor == model.drawnTurn { return made }
        let shown = model.shown
        let geometry = model.geometry
        let rows = shown.rows
        var children: [NSAccessibilityElement] = []
        var index = 0
        for section in shown.sections where !section.items.isEmpty {
            // The heading's band is the one over the section's first row.
            if !section.heading.isEmpty, geometry.headingOf.indices.contains(index),
               let heading = geometry.headingOf[index], geometry.headings.indices.contains(heading) {
                children.append(ResultHeadingElement(
                    list: self, heading: section.heading, band: geometry.headings[heading]))
            }
            for item in section.items {
                guard geometry.rows.indices.contains(index) else { break }
                let speech = RowSpeech(item: item, index: index, count: rows.count, aliases: shown.aliases)
                children.append(ResultRowElement(
                    list: self, item: item, index: index, speech: speech, press: speech.press(shown.press(of: item)),
                    selected: index == shown.selected, band: geometry.rows[index]))
                index += 1
            }
        }
        made = children
        madeFor = model.drawnTurn
        return children
    }

    override func accessibilityChildren() -> [Any]? {
        let list = Handed(self)
        return MainActor.assumeIsolated { Handed(list.value.children()) }.value
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        let list = Handed(self)
        return MainActor.assumeIsolated {
            Handed(list.value.children().filter { ($0 as? ResultRowElement)?.selected == true })
        }.value
    }

    /// No list is said while there are no rows (the note under them says
    /// why).
    override func isAccessibilityElement() -> Bool {
        let view = self.view
        return MainActor.assumeIsolated { !(view?.model?.shown.rows.isEmpty ?? true) }
    }

    override func accessibilityFrame() -> NSRect {
        let view = self.view
        return MainActor.assumeIsolated {
            guard let view, let window = view.window else { return .zero }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }
    }

    /// A band of the list (its y from the rows' top) on the screen, as
    /// scrolled now.
    @MainActor
    static func screenFrame(of band: ClosedRange<Double>, in view: ResultScrollView?) -> NSRect {
        guard let view, let document = view.documentView, let window = view.window else { return .zero }
        let local = CGRect(
            x: Look.listSide, y: band.lowerBound, width: max(0, document.bounds.width - 2 * Look.listSide),
            height: band.upperBound - band.lowerBound)
        return window.convertToScreen(document.convert(local, to: nil))
    }
}

/// Elements handed to and from the main actor from AppKit's accessibility
/// calls, which come on the main thread.
private struct Handed<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// One row for VoiceOver: a row of the list, named by its own name alone
/// (its title, or a card's words), then its subtitle, alias, kind and place
/// as its value ("Application, 1 of 5"), why it is dimmed as its help;
/// selected while it is the selected row, its index its place. Its press
/// runs it, as a click does, and is called by what it does to which row
/// ("Run Command, Capture Window").
final class ResultRowElement: NSAccessibilityElement {
    weak var list: ResultsListElement?
    let item: Item
    let index: Int
    let selected: Bool
    /// What its press is called.
    let press: String
    private let band: ClosedRange<Double>

    @MainActor
    init(
        list: ResultsListElement, item: Item, index: Int, speech: RowSpeech, press: String, selected: Bool,
        band: ClosedRange<Double>
    ) {
        self.list = list
        self.item = item
        self.index = index
        self.selected = selected
        self.press = press
        self.band = band
        super.init()
        setAccessibilityParent(list)
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
        setAccessibilityIdentifier(PanelControl.row.identifier(index))
        setAccessibilityLabel(speech.label)
        setAccessibilityValue(speech.value)
        if let hint = speech.hint { setAccessibilityHelp(hint) }
        setAccessibilitySelected(selected)
        setAccessibilityIndex(index)
    }

    override func accessibilityFrame() -> NSRect {
        // The scroll view, not the list: a view is the main actor's to
        // hand to it.
        let view = self.list?.view, band = self.band
        return MainActor.assumeIsolated { ResultsListElement.screenFrame(of: band, in: view) }
    }

    override func accessibilityPerformPress() -> Bool {
        let view = self.list?.view, item = self.item
        return MainActor.assumeIsolated {
            guard let model = view?.model else { return false }
            model.pressed(item)
            return true
        }
    }

    /// The press, said by what it does and to which row.
    override func accessibilityActionDescription(_ action: NSAccessibility.Action) -> String? {
        action == .press ? press : super.accessibilityActionDescription(action)
    }
}

/// A section's heading for VoiceOver, between the rows, as SwiftUI gives a
/// header.
final class ResultHeadingElement: NSAccessibilityElement {
    weak var list: ResultsListElement?
    private let band: ClosedRange<Double>

    @MainActor
    init(list: ResultsListElement, heading: String, band: ClosedRange<Double>) {
        self.list = list
        self.band = band
        super.init()
        setAccessibilityParent(list)
        setAccessibilityElement(true)
        setAccessibilityRole(.init(rawValue: "AXHeading"))
        setAccessibilityLabel(heading)
    }

    override func accessibilityFrame() -> NSRect {
        // The scroll view, not the list: a view is the main actor's to
        // hand to it.
        let view = self.list?.view, band = self.band
        return MainActor.assumeIsolated { ResultsListElement.screenFrame(of: band, in: view) }
    }
}
#endif
