#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// One element of the accessibility tree, as VoiceOver gets it.
struct AXNode {
    var role: String
    var subrole: String
    var label: String
    var title: String
    var value: String
    var identifier: String
    var size: CGSize
    var depth: Int
    /// The object's class, for reading the dump.
    var kind = ""
    /// The roles of the elements it is inside, nearest last.
    var within: [String]

    var named: String { label.isEmpty ? title : label }

    var line: String {
        var parts = [role + (subrole.isEmpty ? "" : "/\(subrole)")]
        if !named.isEmpty { parts.append("“\(named)”") }
        if !value.isEmpty { parts.append("value “\(value)”") }
        if !identifier.isEmpty { parts.append("#\(identifier)") }
        if !kind.isEmpty { parts.append("[\(kind)]") }
        return String(repeating: "  ", count: depth) + parts.joined(separator: " ")
    }
}

/// Walks a view's accessibility tree (unignored elements only, as an
/// assistive app sees them) and checks it: every control labelled and
/// reached by the keyboard, every picture said or hidden, a busy spinner
/// labelled, nothing of an unknown role saying something.
@MainActor
enum AccessibilityAudit {
    /// Roles a person acts on.
    static let controls: Set<String> = [
        NSAccessibility.Role.button.rawValue, NSAccessibility.Role.checkBox.rawValue,
        NSAccessibility.Role.radioButton.rawValue, NSAccessibility.Role.popUpButton.rawValue,
        NSAccessibility.Role.menuButton.rawValue, NSAccessibility.Role.textField.rawValue,
        NSAccessibility.Role.comboBox.rawValue, NSAccessibility.Role.slider.rawValue,
        NSAccessibility.Role.disclosureTriangle.rawValue, NSAccessibility.Role.incrementor.rawValue,
    ]

    /// An attribute through the old attribute API (what an assistive app's
    /// request is answered with when the element has no method for it).
    static func attribute(_ element: AnyObject, _ attribute: NSAccessibility.Attribute) -> String {
        guard let object = element as? NSObject, let value = object.accessibilityAttributeValue(attribute) else { return "" }
        return text(value)
    }

    static func text(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let text = value as? NSAttributedString { return text.string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    /// A property of the element's own accessibility methods, if it has
    /// that method (SwiftUI's elements and AppKit's views answer them).
    static func own(_ element: AnyObject, _ name: String) -> Any? {
        guard let object = element as? NSObject, object.responds(to: Selector(name)) else { return nil }
        return object.value(forKey: name)
    }

    /// The element's own accessibility methods first, the old attributes
    /// where they say nothing.
    static func read(_ element: AnyObject) -> (role: String, subrole: String, label: String, title: String,
                                              value: String, identifier: String, size: CGSize) {
        func either(_ name: String, _ old: NSAccessibility.Attribute) -> String {
            let new = text(own(element, name))
            return new.isEmpty ? attribute(element, old) : new
        }
        var size = (own(element, "accessibilityFrame") as? NSValue)?.rectValue.size ?? .zero
        if size == .zero, let object = element as? NSObject {
            size = (object.accessibilityAttributeValue(.size) as? NSValue)?.sizeValue ?? .zero
        }
        return (either("accessibilityRole", .role), either("accessibilitySubrole", .subrole),
                either("accessibilityLabel", .description), either("accessibilityTitle", .title),
                either("accessibilityValue", .value), either("accessibilityIdentifier", .identifier), size)
    }

    /// The elements an assistive app sees: those that are elements, with
    /// what is inside the others (plain views, groups SwiftUI folds away)
    /// taken up into their place.
    static func nodes(of root: NSView) -> [AXNode] {
        var found: [AXNode] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ element: AnyObject, depth: Int, within: [String]) {
            guard seen.insert(ObjectIdentifier(element)).inserted, found.count < 5000 else { return }
            let isElement = (own(element, "isAccessibilityElement") as? NSNumber)?.boolValue ?? true
            var depth = depth
            var within = within
            if isElement || element === root {
                let read = read(element)
                found.append(AXNode(
                    role: read.role, subrole: read.subrole, label: read.label, title: read.title, value: read.value,
                    identifier: read.identifier, size: read.size, depth: depth,
                    kind: String(describing: type(of: element)), within: within))
                depth += 1
                within.append(read.role)
            }
            var children = own(element, "accessibilityChildren") as? [Any] ?? []
            if children.isEmpty, let object = element as? NSObject {
                children = object.accessibilityAttributeValue(.children) as? [Any] ?? []
            }
            for child in children { walk(child as AnyObject, depth: depth, within: within) }
        }
        walk(root, depth: 0, within: [])
        return found
    }

    /// The tree's problems, each a line; `panel` holds every control to the
    /// panel's keyboard map (`PanelControl`).
    static func problems(_ nodes: [AXNode], panel: Bool) -> [String] {
        var problems: [String] = []
        for node in nodes {
            // Links and the like inside a text view are the text view's to
            // give (VoiceOver reads them in its text).
            if node.within.contains(NSAccessibility.Role.textArea.rawValue) { continue }
            // A scroll bar is the system's own, its parts too.
            if node.within.contains(NSAccessibility.Role.scrollBar.rawValue) { continue }
            let role = node.role
            if controls.contains(role) {
                if node.named.isEmpty && !(role == NSAccessibility.Role.textField.rawValue && !node.identifier.isEmpty) {
                    problems.append("a \(role) has no label: \(node.line)")
                }
                if node.size.width < 1 || node.size.height < 1 {
                    problems.append("a \(role) has no size: \(node.line)")
                }
                if panel {
                    if let control = PanelControl(identifier: node.identifier) {
                        if control == .action && node.value.isEmpty {
                            problems.append("an action says no keys: \(node.line)")
                        }
                    } else {
                        problems.append("a \(role) the keyboard map doesn't name: \(node.line)")
                    }
                }
            }
            if role == NSAccessibility.Role.image.rawValue && node.named.isEmpty {
                problems.append("a picture says nothing (label it, or hide it): \(node.line)")
            }
            if role == NSAccessibility.Role.busyIndicator.rawValue || role == NSAccessibility.Role.progressIndicator.rawValue,
               node.named.isEmpty {
                problems.append("a progress indicator has no label: \(node.line)")
            }
            if role == NSAccessibility.Role.unknown.rawValue && !node.named.isEmpty {
                problems.append("an element of unknown role: \(node.line)")
            }
        }
        return problems
    }

    /// The host of the last audit, while a test keeps it (`keepsHost`):
    /// left in its window, to look inside after the audit.
    static var lastHost: NSView?
    static var lastWindow: NSWindow?
    static var keepsHost = false

    /// Tells AppKit and SwiftUI an assistive app is here, as VoiceOver
    /// does on connecting: SwiftUI only builds its elements for one.
    static func switchOn() {
        for name in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: name))
        }
    }

    /// The view's tree drawn in a window as the snapshots are, written to
    /// the snapshots artifact (`a11y/<name>.txt`), and its problems.
    static func audit<V: View>(
        _ name: String, _ view: V, size: CGSize, panel: Bool = true
    ) throws -> (nodes: [AXNode], problems: [String]) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = SnapshotWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        switchOn()
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        // Asked once, the elements are made; asked again, they're there.
        _ = nodes(of: host)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let nodes = nodes(of: host)
        defer { window.orderOut(nil) }
        lastHost = keepsHost ? host : nil
        lastWindow = keepsHost ? window : nil
        let problems = problems(nodes, panel: panel)
        let out = Snapshot.outFolder.appendingPathComponent("a11y")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let text = nodes.map(\.line).joined(separator: "\n")
            + (problems.isEmpty ? "" : "\n\nProblems:\n" + problems.joined(separator: "\n")) + "\n"
        try text.write(to: out.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        if !keepsHost { window.contentView = nil }
        return (nodes, problems)
    }
}

/// Every state the panel can be in, and Settings, through the audit:
/// each row one button said with its kind and place, the field a search
/// field, every control labelled and reached by the keys.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    static let panelSize = CGSize(width: Look.panelWidth, height: Look.panelHeight)

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        ResultScroller.scrollerStyle = .overlay
    }

    /// Every recorded state with rows.
    static let states = [
        "01-empty", "02-saf", "03-rep", "04-calc", "05-command-held", "06-aliases", "07-dimmed", "08-clipboard",
        "09-no-results", "10-files-name", "11-files-note", "12-toast", "13-footer-secondary", "18-kept-open",
        "26-fade", "27-scrolled", "33-reconnecting", "58-calc-feet", "62-calc-money", "64-calc-card-below",
        "67-files-view", "68-files-listing", "69-files-recent", "70-files-empty", "71-files-access-lost",
        "72-settings-option",
    ]

    func testEveryStateOfTheSearch() throws {
        var failures: [String] = []
        for name in Self.states {
            let shot = try SnapshotTests.shot(name)
            let shown = try XCTUnwrap(shot.shown, "\(name): no rows recorded")
            let field = KeyField.search()
            field.stringValue = shown.query
            let state = PanelState()
            state.isKey = true
            state.keptOpen = name == "18-kept-open"
            let results = ResultsModel()
            var rows = shown
            rows.actions = nil
            results.restore(rows)
            if name == "33-reconnecting" { results.setAway(true) }
            let drawn = results.shown
            let (nodes, problems) = try AccessibilityAudit.audit(
                name, PanelView(field: field, state: state, results: results), size: Self.panelSize)
            failures += problems.map { "\(name): \($0)" }

            // The field: a search field, labelled.
            let fields = nodes.filter { $0.identifier == PanelControl.search.identifier() }
            if fields.count != 1 || fields.first?.subrole != NSAccessibility.Subrole.searchField.rawValue
                || fields.first?.label != KeyField.searchLabel {
                failures.append("\(name): the search field isn't one search field labelled “\(KeyField.searchLabel)”")
            }
            // Each row once, said as `RowSpeech` has it.
            let said = nodes.filter { PanelControl(identifier: $0.identifier) == .row }
            if said.count != drawn.rows.count {
                failures.append("\(name): \(said.count) rows said, \(drawn.rows.count) shown")
            }
            for node in said {
                guard let index = Int(node.identifier.split(separator: ".").last ?? ""), drawn.rows.indices.contains(index)
                else { failures.append("\(name): a row's identifier names no row: \(node.line)"); continue }
                let speech = RowSpeech(item: drawn.rows[index], index: index, count: drawn.rows.count, aliases: drawn.aliases)
                if node.named != speech.label || node.value != speech.value {
                    failures.append("\(name): row \(index) says “\(node.named)”, “\(node.value)”, not “\(speech.label)”, “\(speech.value)”")
                }
            }
            // The bar's actions, each with its keys in words.
            for (index, entry) in (drawn.footer?.entries ?? []).enumerated() {
                let node = nodes.first { $0.identifier == PanelControl.action.identifier(index) }
                if node?.named != entry.label || node?.value != entry.spoken {
                    failures.append("\(name): the bar's “\(entry.label)” isn't said with “\(entry.spoken)”")
                }
            }
            // Read in order: the field, the rows, then the bar.
            if let firstRow = nodes.firstIndex(where: { PanelControl(identifier: $0.identifier) == .row }),
               let firstAction = nodes.firstIndex(where: { PanelControl(identifier: $0.identifier) == .action }),
               firstAction < firstRow {
                failures.append("\(name): VoiceOver reaches the bar before the rows")
            }
            if state.keptOpen, !nodes.contains(where: { $0.identifier == PanelControl.pin.identifier() }) {
                failures.append("\(name): the pin isn't there")
            }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// The view that asks for access to files: its title a heading, then
    /// its three buttons in order, each a button with its label, and the
    /// one the keys are on selected.
    func testTheViewThatAsksForAccess() throws {
        var failures: [String] = []
        for name in ["65-files-access", "66-files-access-buttons"] {
            let shown = try XCTUnwrap(try SnapshotTests.shot(name).shown, "\(name): nothing recorded")
            let access = try XCTUnwrap(shown.access, "\(name): no access view recorded")
            let field = KeyField.search()
            field.stringValue = shown.query
            let state = PanelState()
            state.isKey = true
            let results = ResultsModel()
            results.restore(shown)
            let (nodes, problems) = try AccessibilityAudit.audit(
                name, PanelView(field: field, state: state, results: results), size: Self.panelSize)
            failures += problems.map { "\(name): \($0)" }
            let buttons = nodes.filter { PanelControl(identifier: $0.identifier) == .fileAccess }
            if buttons.map(\.identifier) != access.buttons.indices.map({ PanelControl.fileAccess.identifier($0) }) {
                failures.append("\(name): the buttons aren't read in order: \(buttons.map(\.line))")
            }
            for (node, button) in zip(buttons, access.buttons) {
                if node.role != NSAccessibility.Role.button.rawValue || node.named != button.label {
                    failures.append("\(name): “\(button.label)” is said as \(node.line)")
                }
            }
            if !nodes.contains(where: { $0.named == access.title || $0.value == access.title }) {
                failures.append("\(name): its title isn't said")
            }
            if !nodes.contains(where: { $0.named == access.note || $0.value == access.note }) {
                failures.append("\(name): its note isn't said")
            }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// The rows are rows of the list itself, as VoiceOver needs to say
    /// "selected" and "2 of 3": each its own child, selected only while it
    /// is the selected row, its place its index; between them the
    /// sections' headings, and nothing else. Each is named by its own name
    /// once; its press says what it does to which row, and runs it.
    func testTheRowsAreRowsOfTheList() throws {
        let capture = Item(id: "command:capture-window", source: "command", title: "Capture Window", actions: ["run"])
        let safari = Item(id: "app:Safari", source: "app", title: "Safari", actions: ["open", "reveal"])
        let notes = Item(id: "app:Notes", source: "app", title: "Notes", actions: ["open"])
        let shown = ResultsShown(
            sections: [
                ResultSection(heading: "Commands", items: [capture]),
                ResultSection(heading: "Applications", items: [safari, notes]),
            ],
            selected: 1,
            rowFooters: [
                capture.id: [.init(label: "Run Command", keys: ["↵"]), .init(label: "Actions", keys: ["⌘", "K"])],
                safari.id: [.init(label: "Open Application", keys: ["↵"])],
            ])
        let field = KeyField.search()
        let state = PanelState()
        state.isKey = true
        let results = ResultsModel()
        var ran: [String] = []
        results.onRun = { ran.append($0.id) }
        results.restore(shown)
        AccessibilityAudit.keepsHost = true
        defer {
            AccessibilityAudit.keepsHost = false
            AccessibilityAudit.lastWindow?.contentView = nil
            AccessibilityAudit.lastHost = nil
            AccessibilityAudit.lastWindow = nil
        }
        let (nodes, problems) = try AccessibilityAudit.audit(
            "rows-of-the-list", PanelView(field: field, state: state, results: results), size: Self.panelSize)
        XCTAssertEqual(problems, [])

        // Each row once, a row inside the list, and no other row anywhere.
        let rows = nodes.filter { PanelControl(identifier: $0.identifier) == .row }
        XCTAssertEqual(rows.map(\.named), ["Capture Window", "Safari", "Notes"])
        for row in rows {
            XCTAssertEqual(row.role, NSAccessibility.Role.row.rawValue, row.line)
            XCTAssertEqual(row.within.last, NSAccessibility.Role.list.rawValue, row.line)
        }
        XCTAssertEqual(nodes.filter { $0.role == NSAccessibility.Role.list.rawValue && $0.named == "Results" }.count, 1)

        let host = try XCTUnwrap(Self.lastHost)
        let scroll = try XCTUnwrap(Self.find(ResultScrollView.self, in: host))
        let list = scroll.rowsElement
        let children = list.accessibilityChildren() ?? []
        // The list's own children: the headings and the rows, in order.
        let said = children.map { child -> String in
            if let row = child as? ResultRowElement { return "row \(row.accessibilityLabel() ?? "")" }
            return "\((child as? NSAccessibilityElement)?.accessibilityRole()?.rawValue ?? "?") "
                + ((child as? NSAccessibilityElement)?.accessibilityLabel() ?? "")
        }
        XCTAssertEqual(said, [
            "AXHeading Commands", "row Capture Window", "AXHeading Applications", "row Safari", "row Notes",
        ])
        let elements = children.compactMap { $0 as? ResultRowElement }
        XCTAssertEqual(elements.map { $0.isAccessibilitySelected() }, [false, true, false])
        XCTAssertEqual(elements.map { $0.accessibilityIndex() }, [0, 1, 2])
        XCTAssertTrue(elements.allSatisfy { $0.accessibilityParent() as? ResultsListElement === list })
        let selected = (list.accessibilitySelectedChildren() ?? []).compactMap { $0 as? ResultRowElement }
        XCTAssertEqual(selected.map(\.index), [1])
        XCTAssertEqual(
            elements.map { $0.accessibilityValue() as? String },
            shown.rows.indices.map { RowSpeech(item: shown.rows[$0], index: $0, count: 3).value })
        XCTAssertTrue(elements.allSatisfy { ($0.accessibilityValue() as? String)?.hasSuffix(" of 3") == true })
        // Its press: what it does, then the row, the row's name once.
        XCTAssertEqual(elements.map { $0.accessibilityActionDescription(.press) }, [
            "Run Command, Capture Window", "Open Application, Safari", "Choose, Notes",
        ])
        for element in elements {
            let label = element.accessibilityLabel() ?? ""
            XCTAssertFalse(label.contains(","), "the row's name is its own alone: \(label)")
        }
        // Each where it is drawn: a row's height, inside the list.
        let listFrame = list.accessibilityFrame()
        for element in elements {
            let frame = element.accessibilityFrame()
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertTrue(listFrame.insetBy(dx: -1, dy: -1).contains(frame), "\(frame) in \(listFrame)")
        }
        // A press runs the row, as ↵ does.
        XCTAssertTrue(elements[0].accessibilityPerformPress())
        XCTAssertEqual(ran, [capture.id])

        // The selection moves: the list says so the next time it is asked.
        results.select(2)
        let after = (list.accessibilityChildren() ?? []).compactMap { $0 as? ResultRowElement }
        XCTAssertEqual(after.map { $0.isAccessibilitySelected() }, [false, false, true])
        XCTAssertEqual((list.accessibilitySelectedChildren() ?? []).compactMap { ($0 as? ResultRowElement)?.index }, [2])
    }

    /// A long list: every row of the answer is a row of the list, built as
    /// a view or not, each saying its place ("x of y") and its index, and
    /// only the selected one selected.
    func testEveryRowOfALongListSaysItsPlace() throws {
        let count = 120
        let items = (0..<count).map { Item(id: "app:App\($0)", source: "app", title: "App \($0)", actions: ["open"]) }
        let shown = ResultsShown(sections: [ResultSection(heading: "Applications", items: items)], selected: 0)
        let field = KeyField.search()
        let state = PanelState()
        state.isKey = true
        let results = ResultsModel()
        results.restore(shown)
        AccessibilityAudit.keepsHost = true
        defer {
            AccessibilityAudit.keepsHost = false
            AccessibilityAudit.lastWindow?.contentView = nil
            AccessibilityAudit.lastHost = nil
            AccessibilityAudit.lastWindow = nil
        }
        _ = try AccessibilityAudit.audit(
            "rows-of-a-long-list", PanelView(field: field, state: state, results: results), size: Self.panelSize)
        let host = try XCTUnwrap(Self.lastHost)
        let list = try XCTUnwrap(Self.find(ResultScrollView.self, in: host)).rowsElement
        XCTAssertEqual(list.accessibilityRole(), .list)
        let rows = (list.accessibilityChildren() ?? []).compactMap { $0 as? ResultRowElement }
        XCTAssertEqual(rows.count, count)
        XCTAssertTrue(rows.allSatisfy { $0.accessibilityRole() == .row })
        XCTAssertEqual(rows.map { $0.accessibilityIndex() }, Array(0..<count))
        XCTAssertEqual(rows.map { $0.accessibilityLabel() ?? "" }, items.map(\.title))
        for (index, row) in rows.enumerated() {
            let value = row.accessibilityValue() as? String ?? ""
            XCTAssertTrue(value.hasSuffix("\(index + 1) of \(count)"), "row \(index) says “\(value)”")
        }
        XCTAssertEqual(rows.filter { $0.isAccessibilitySelected() }.map(\.index), [0])

        // The last row selected: it alone is, far below what is drawn.
        results.select(count - 1)
        let after = (list.accessibilityChildren() ?? []).compactMap { $0 as? ResultRowElement }
        XCTAssertEqual(after.filter { $0.isAccessibilitySelected() }.map(\.index), [count - 1])
        XCTAssertEqual(
            (list.accessibilitySelectedChildren() ?? []).compactMap { ($0 as? ResultRowElement)?.index }, [count - 1])
    }

    /// What is held, with a name too long for its chip: the chip shows the
    /// name shortened, and its two buttons (the chip's own press, and the ✕
    /// that lets go) are named from the full name, as its help gives it.
    func testTheHeldChipsButtonsSayItsFullName() throws {
        let name = "Quarterly report for the board 2026.pdf"
        let held = Contract.HeldState(
            id: "h1", what: .files, origin: .drop, label: name, kind: .pdf, count: 1, rows: [])
        XCTAssertNotEqual(held.shortLabel, name, "the name fits the chip whole")
        let shot = try SnapshotTests.shot("01-empty")
        var rows = try XCTUnwrap(shot.shown)
        rows.actions = nil
        let field = KeyField.search()
        let state = PanelState()
        state.isKey = true
        state.held = held
        let results = ResultsModel()
        results.restore(rows)
        let (nodes, problems) = try AccessibilityAudit.audit(
            "held-long-name", PanelView(field: field, state: state, results: results), size: Self.panelSize)
        XCTAssertEqual(problems, [])
        let preview = try XCTUnwrap(nodes.first { $0.identifier == PanelControl.held.identifier(0) }, "no chip")
        let letGo = try XCTUnwrap(nodes.first { $0.identifier == PanelControl.held.identifier(1) }, "no ✕")
        XCTAssertEqual(preview.role, NSAccessibility.Role.button.rawValue)
        XCTAssertEqual(letGo.role, NSAccessibility.Role.button.rawValue)
        XCTAssertEqual(preview.named, "Preview \(name)")
        XCTAssertEqual(letGo.named, "Let Go of \(name)")
        XCTAssertEqual(letGo.named, CloseName.letGo(held))
        // Nothing is named by the shortened name.
        let cut = nodes.filter { $0.named.contains(held.shortLabel) || $0.value.contains(held.shortLabel) }
        XCTAssertEqual(cut.map(\.line), [])
    }

    /// The first view of a type inside a view.
    static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let found = view as? T { return found }
        for subview in view.subviews { if let found = find(type, in: subview) { return found } }
        return nil
    }

    /// The host the last audit drew, kept for a test to look inside.
    static var lastHost: NSView? { AccessibilityAudit.lastHost }

    func testTheViews() throws {
        var failures: [String] = []
        for name in ["19-list-view", "20-list-detail", "21-detail", "22-form"] {
            let fixture = try ViewSnapshotTests.fixture(name)
            let push: Contract.PushViewData = try XCTUnwrap(fixture["pushView"]).decode()
            let open = OpenView(viewId: push.viewId, view: push.view)
            let field = KeyField.search()
            if let list = open.list {
                field.setPlaceholder(list.searchPlaceholder ?? "Search \(list.title)…", label: list.title)
            } else {
                field.isHidden = true
            }
            let state = PanelState()
            state.isKey = true
            let views = ViewsModel()
            views.show(open)
            let (nodes, problems) = try AccessibilityAudit.audit(
                name, PanelView(field: field, state: state, results: ResultsModel(), views: views), size: Self.panelSize)
            failures += problems.map { "\(name): \($0)" }
            if !nodes.contains(where: { $0.identifier == PanelControl.back.identifier() && $0.named == "Back" }) {
                failures.append("\(name): no Back button")
            }
            if open.list?.filter != nil,
               !nodes.contains(where: { $0.identifier == PanelControl.filter.identifier() && !$0.value.isEmpty }) {
                failures.append("\(name): the filter isn't said with its choice")
            }
            if case .form(let form) = open.view {
                let fields = nodes.filter { PanelControl(identifier: $0.identifier) == .formField }
                if fields.isEmpty { failures.append("\(name): no form field named") }
                // Each field said once: what is drawn over a control is
                // the control's to say.
                for (identifier, said) in Dictionary(grouping: fields, by: \.identifier) where said.count > 1 {
                    failures.append("\(name): \(identifier) is said \(said.count) times: "
                        + said.map(\.line).joined(separator: "; "))
                }
                if !nodes.contains(where: { $0.named == form.submit }) {
                    failures.append("\(name): no “\(form.submit)” button")
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testTheAwayNotices() throws {
        var failures: [String] = []
        for kind in [AwayNotice.Kind.connecting, .notRunning, .refused, .notFound] {
            let notice = AwayNotice(kind: kind)
            let state = PanelState()
            state.notice = notice
            let (nodes, problems) = try AccessibilityAudit.audit(
                "away-\(kind)", PanelView(field: KeyField.search(), state: state, results: ResultsModel()),
                size: Self.panelSize)
            failures += problems.map { "away-\(kind): \($0)" }
            if !nodes.contains(where: { $0.named == notice.title || $0.value == notice.title }) {
                failures.append("away-\(kind): “\(notice.title)” isn't said")
            }
            let open = nodes.contains { $0.identifier == PanelControl.openOfflane.identifier() }
            if open != notice.offersOpen { failures.append("away-\(kind): Open Offlane \(open ? "shown" : "missing")") }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// Settings is standard controls: each labelled (full keyboard access
    /// reaches them as it reaches any window's).
    func testSettings() async throws {
        let snapshots = SettingsSnapshotTests()
        let model = try await snapshots.model(SettingsSnapshotTests.settings)
        var failures: [String] = []
        for kind in SettingsPaneKind.allCases {
            let (nodes, problems) = try AccessibilityAudit.audit(
                "settings-\(kind.rawValue)", kind.view(model), size: SettingsSnapshotTests.size, panel: false)
            failures += problems.map { "settings-\(kind.rawValue): \($0)" }
            if !nodes.contains(where: { AccessibilityAudit.controls.contains($0.role) }) {
                failures.append("settings-\(kind.rawValue): no controls found")
            }
        }
        try await snapshots.tearDown()
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }
}

/// What VoiceOver is told as it happens, through a fake core over a
/// socket; and the list's filter reached by ⌘P.
extension PanelCoreTests {
    func testTheAwayNoticeIsSaidAsTheCoreGoes() async throws {
        _ = try await start(FakeScenario(
            name: "away",
            searches: ["": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Safari")])])]))
        var said: [String] = []
        controller.results.announce = { said.append($0) }
        controller.show()
        server?.stop()
        try await eventually("the notice said") { said.contains(AwayNotice(kind: .notRunning).title) }
    }

    func testTheFilterOpensWithCommandPAndChoosing() async throws {
        let core = try await start(FakeScenario(name: "views"))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("20-list-detail")))
        try await eventually("the list") { self.controller.views.top?.viewId == "v2" }
        XCTAssertEqual(controller.panel.onKeyDown?(try key("p", keyCode: 35, flags: .command)), true)
        try await eventually("the filter's menu") { self.controller.choiceMenu?.isVisible == true }
        let menu = try XCTUnwrap(controller.choiceMenu)
        // A child of the panel, which stays; the keys in its filter.
        XCTAssertTrue(menu.parent === controller.panel)
        XCTAssertTrue(menu.firstResponder === menu.filter.currentEditor())
        XCTAssertEqual(menu.filter.accessibilityLabel(), "Search Type")
        XCTAssertEqual(menu.list.accessibilityLabel(), "Type")
        XCTAssertEqual(menu.frame.width, Look.choiceNarrow)
        let options = (menu.list.accessibilityChildren() ?? []).compactMap { $0 as? ChoiceOptionElement }
        XCTAssertEqual(options.first?.accessibilityLabel(), "All Types")
        XCTAssertEqual(options.first?.active, true)
        // Typed, narrowed as the launcher compares text; ↵ takes it.
        menu.filter.stringValue = "lin"
        menu.filter.onText?("lin", false)
        XCTAssertEqual(menu.choices.shown.map(\.label), ["Links"])
        XCTAssertEqual(menu.filter.onCommand?(.enter), true)
        try await eventually("chosen") { self.controller.views.top?.chosenFilter == "link" }
        XCTAssertNil(controller.choiceMenu)
        XCTAssertFalse(menu.isVisible)
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor())
    }
}
#endif
