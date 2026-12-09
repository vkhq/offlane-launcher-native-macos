#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The views the core opens, as the panel draws them, from their fixtures
/// (`fixtures/<name>.json`'s `pushView`): a list, a list with its filter
/// and the detail pane, a page of markdown with its facts, and a form with
/// the error its fixture's core gives. Each in dark and light (the panel
/// is dark in both).
@MainActor
final class ViewSnapshotTests: XCTestCase {
    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        ResultScroller.scrollerStyle = .overlay
    }

    static func fixture(_ name: String) throws -> JSONObject {
        let data = try Data(contentsOf: Snapshot.repo.appendingPathComponent("fixtures/\(name).json"))
        return try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: data).objectValue)
    }

    /// The panel with `open` on top, as `PanelCore` sets it up.
    /// (`variant`, if given, names a golden of its own beside the state's.)
    func view(
        _ name: String, variant: String? = nil, combo: Contract.ComboShown? = nil,
        change: (inout OpenView) -> Void = { _ in }
    ) throws {
        let fixture = try Self.fixture(name)
        let push: Contract.PushViewData = try XCTUnwrap(fixture["pushView"]).decode()
        try view(
            name, variant: variant, open: OpenView(viewId: push.viewId, view: push.view), fixture: fixture, combo: combo,
            change: change)
    }

    func view(
        _ name: String, variant: String? = nil, open: OpenView, fixture: JSONObject = [:],
        combo: Contract.ComboShown? = nil, change: (inout OpenView) -> Void = { _ in }
    ) throws {
        var open = open
        if let errors = fixture["submit"]?.objectValue?["errors"]?.objectValue {
            open.errors = errors.reduce(into: [:]) { $0[$1.key] = $1.value.stringValue ?? "" }
        }
        change(&open)
        for look in Snapshot.Look.allCases {
            let field = KeyField.search()
            if let list = open.list {
                field.setPlaceholder(list.searchPlaceholder ?? "Search \(list.title)…", label: list.title)
                field.stringValue = open.fieldText
            } else if let grid = open.grid, open.gridSearched {
                field.setPlaceholder(grid.searchPlaceholder ?? "Search \(grid.title)…", label: grid.title)
                field.stringValue = open.fieldText
            } else {
                field.isHidden = true
            }
            let state = PanelState()
            state.isKey = true
            let views = ViewsModel()
            views.comboKey = combo
            views.show(open)
            try Snapshot.check(
                [name, variant].compactMap { $0 }.joined(separator: "-"), PanelView(field: field, state: state, results: ResultsModel(), views: views), look: look)
        }
    }

    /// What the core holds after a drop, as its chip before the field
    /// (HeldChip.tsx), the field asking what to do with it; a link's with
    /// its icon.
    func testWhatIsHeld() throws {
        let file = Contract.HeldState(
            id: "h1", what: .files, origin: .drop, label: "Quarterly report final draft.pdf", kind: .pdf, count: 1, rows: [])
        let link = Contract.HeldState(
            id: "h2", what: .link, origin: .drop, label: "example.com", kind: .file, count: 1, rows: [])
        for (name, held) in [("24-held", file), ("24-held-link", link)] {
            for look in Snapshot.Look.allCases {
                let field = KeyField.search()
                field.setPlaceholder(KeyField.heldPlaceholder, label: KeyField.searchLabel)
                let state = PanelState()
                state.isKey = true
                state.held = held
                try Snapshot.check(name, PanelView(field: field, state: state, results: ResultsModel(), views: ViewsModel()), look: look)
            }
        }
        XCTAssertEqual(HeldChip.icon(file), "FilePdf")
        XCTAssertEqual(HeldChip.icon(link), "Link2")
    }

    func testAListView() throws {
        try view("19-list-view")
    }

    func testAListWithItsFilterAndDetail() throws {
        // As the Electron launcher was captured (the first row's text),
        // then with the picture row's sample.
        try view("20-list-detail")
        try view("20-list-detail", variant: "image") { $0.selectedId = "clip:3" }
    }

    /// A list with nothing in it: the words in its rows' place.
    func testAnEmptyList() throws {
        try view("42-empty-list")
    }

    /// The launcher's own keys (⌘/), as a page: the keys it answers, by
    /// group, and the sets of ⌃ keys at the side.
    func testTheKeysPage() throws {
        let page = LauncherKeys.view(sets: KeyRules.defaultMoveKeys)
        try view("41-keys", open: OpenView(viewId: LauncherKeysTable.viewId, view: .detail(page)))
    }

    /// Character Finder (GridView.tsx): eight across under each section's
    /// name, the first cell selected, the group filter, the cell's name and
    /// keys in the bar.
    func testAGridOfCharacters() throws {
        try view("43-grid-characters")
        try view("43-grid-characters", variant: "moved") { $0.selectedId = "character:🙂" }
    }

    /// Window List's thumbnails: three across, each window's picture fitted
    /// in its cell with the picture's corner.
    func testAGridOfWindows() throws {
        IconStore.shared.reset()
        let tints: [NSColor] = [.systemBlue, .systemTeal, .systemYellow, .systemGray, .black]
        for (index, tint) in tints.enumerated() {
            IconStore.shared.put("window-shot:\(101 + index)", Self.thumbnail(tint))
        }
        defer { IconStore.shared.reset() }
        try view("44-grid-windows")
    }

    /// A window's picture as a thumbnail shows one: its title bar over its
    /// content, 16 by 10.
    static func thumbnail(_ tint: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 160, height: 100), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.9, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: 14).fill()
            tint.withAlphaComponent(0.6).setFill()
            NSRect(x: 12, y: 24, width: rect.width - 24, height: rect.height - 36).fill()
            return true
        }
    }

    func testADetailView() throws {
        try view("21-detail")
    }

    func testAFormWithAnError() throws {
        try view("22-form")
    }

    /// The same form's last fields, where the page has them after scrolling:
    /// a choice whose options have pictures (the empty one's grid), the
    /// tags as chips, the hotkey and the checkbox.
    func testAFormsLowerFields() throws {
        try view("22-form", variant: "lower") { open in
            guard case .form(var form) = open.view else { return }
            form.fields = form.fields.dropFirst(3).map { field in
                guard case .dropdown(var choice) = field else { return field }
                choice.value = ""
                choice.options = Self.pictured
                return .dropdown(choice)
            }
            open.view = .form(form)
            open.values = nil
            open.errors = [:]
        }
    }

    /// With Combo Key on, a hotkey of the modifiers it stands for is
    /// written with ✦ in their place.
    func testAFormsHotkeyWithComboKey() throws {
        try view("22-form", variant: "combo", combo: Contract.ComboShown(shift: false)) { open in
            guard case .form(var form) = open.view else { return }
            form.fields = form.fields.dropFirst(6).map { field in
                guard case .hotkey(var hotkey) = field else { return field }
                hotkey.value = "Control+Alt+Command+G"
                return .hotkey(hotkey)
            }
            open.view = .form(form)
            open.values = nil
            open.errors = [:]
        }
    }

    /// A form whose fields are all ticks (Remove App…): rows across the
    /// panel, a long path wrapping whole.
    func testAFormOfTicks() throws {
        try view("45-form-ticks")
    }

    /// A menu whose every choice has a note (Restore Backup's sizes): no
    /// rule anywhere, as nothing is set apart.
    func testAChoiceMenuOfNotedChoices() throws {
        let options = [("Today, 09:12", "3.1 MB"), ("Yesterday, 18:40", "3.0 MB"), ("1 December, 08:05", "2.7 MB")]
        var menu = ChoiceMenu(
            options: options.enumerated().map { ChoiceMenu.Option(value: "\($0.offset)", label: $0.element.0, note: $0.element.1) },
            value: "0")
        menu.move(0)
        XCTAssertFalse((0..<3).contains { menu.ruled($0) })
        let size = CGSize(width: KitLook.formField, height: 3 * KitLook.choiceRow + 2 * KitLook.choicePadding + 20)
        for look in Snapshot.Look.allCases {
            try Snapshot.check("23-choices-noted", ChoiceRowsView(menu: menu).panelLook(), look: look, size: size)
        }
    }

    /// Options with pictures: the empty one's grid, an app's icon by its
    /// path, and one without (its room kept).
    static let pictured = [
        Contract.FormOption(value: "", label: "Default Browser"),
        Contract.FormOption(value: "safari", label: "Safari", iconKey: "/Applications/Safari.app"),
        Contract.FormOption(value: "other", label: "Other", note: "Not Installed"),
    ]

    /// A choice's menu with pictures before its options (Menu.tsx's rows).
    func testAChoiceMenuWithPictures() throws {
        var menu = ChoiceMenu(
            options: Self.pictured.map {
                ChoiceMenu.Option(
                    value: $0.value, label: $0.label, note: $0.note,
                    picture: ChoiceMenu.Picture.of($0, among: Self.pictured))
            },
            value: "safari")
        menu.move(0)
        let size = CGSize(width: KitLook.formField, height: 3 * KitLook.choiceRow + 2 * KitLook.choicePadding + 20)
        for look in Snapshot.Look.allCases {
            try Snapshot.check("23-choices-pictured", ChoiceRowsView(menu: menu).panelLook(), look: look, size: size)
        }
    }
}
#endif
