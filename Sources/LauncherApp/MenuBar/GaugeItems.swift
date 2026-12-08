#if canImport(AppKit)
import AppKit
import LauncherKit

/// The menu bar's gauges, each an item of its own beside the launcher's
/// icon, kept as the core says they are (`launcher.gauges`, then
/// `launcher:gauges`): words alone, no picture, in digits of one width so
/// it doesn't change size as they change. A gauge's menu is asked for each
/// time it opens, as its details are read only then (`launcher.gaugeMenu`).
@MainActor
final class GaugeItems {
    @MainActor private final class Shown: NSObject, NSMenuDelegate {
        let id: String
        let item: NSStatusItem
        var title = ""
        var label = ""
        weak var owner: GaugeItems?
        private var asking: Task<Void, Never>?

        init(id: String, item: NSStatusItem, owner: GaugeItems) {
            self.id = id
            self.item = item
            self.owner = owner
            super.init()
            let menu = NSMenu(title: Gauges.names[id] ?? id)
            menu.autoenablesItems = false
            menu.delegate = self
            item.menu = menu
            fill(nil)
        }

        func fill(_ answer: Contract.GaugeMenu?) {
            guard let menu = item.menu, let owner else { return }
            menu.removeAllItems()
            for one in owner.builder.items(Gauges.entries(id: id, menu: answer)) { menu.addItem(one) }
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            asking?.cancel()
            let id = id
            asking = Task { [weak self] in
                guard let ask = self?.owner?.askMenu else { return }
                let answer = await ask(id)
                guard !Task.isCancelled else { return }
                self?.fill(answer.flatMap { Gauges.menu($0, id: id) })
            }
        }
    }

    private let statusBar: NSStatusBar
    private var shown: [Shown] = []
    /// A gauge's menu from the core; nil when it can't be asked.
    var askMenu: (String) async -> Contract.GaugeMenu? = { _ in nil }
    /// An entry of a gauge's menu was chosen.
    var onCommand: (MenuBarMenu.Command) -> Void = { _ in }
    fileprivate lazy var builder = MenuBuilder { [weak self] command in self?.onCommand(command) }

    init(statusBar: NSStatusBar = .system) {
        self.statusBar = statusBar
    }

    /// The gauges' ids, as they show.
    var ids: [String] { shown.map(\.id) }

    /// Draws `lines` (checked as they came), and nothing else.
    func sync(_ given: [Contract.GaugeLine]) {
        let lines = Gauges.lines(given)
        if lines.map(\.id.rawValue) != ids {
            clear()
            // Made last first: each new item goes to the left of those
            // before it, so they read in the core's order.
            shown = lines.reversed().map { line in
                Shown(id: line.id.rawValue, item: statusBar.statusItem(withLength: NSStatusItem.variableLength), owner: self)
            }.reversed()
        }
        for (line, one) in zip(lines, shown) {
            let title = Gauges.title(line)
            if one.title != title, let button = one.item.button {
                one.title = title
                button.attributedTitle = NSAttributedString(string: title, attributes: [.font: Self.font])
            }
            if one.label != line.label, let button = one.item.button {
                one.label = line.label
                button.toolTip = line.label
                button.setAccessibilityLabel(line.label)
            }
        }
    }

    /// Takes every one out of the menu bar.
    func clear() {
        for one in shown { statusBar.removeStatusItem(one.item) }
        shown = []
    }

    /// The menu bar's own font, with digits of one width.
    static var font: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }
}
#endif
