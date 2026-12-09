import Foundation

/// The menu bar's gauges as the launcher draws them (the reference's
/// `gauges.ts`): what the core said of them, checked before it is drawn,
/// the words each shows in the menu bar, and each one's menu. The core
/// decides what each says and reads it; this only checks it and lays it out.
public enum Gauges {
    /// The gauges there are, in the order they show in.
    public static let ids = ["cpu", "memory", "battery", "network"]
    /// What each is called, at the top of its menu and before its words.
    public static let names = ["cpu": "CPU", "memory": "Memory", "battery": "Battery", "network": "Network"]
    /// The most apps a gauge's menu lists.
    public static let topApps = 5
    static let maxTitle = 40
    static let maxLabel = 100
    static let maxLine = 200
    static let maxLines = 12

    /// The first `count` UTF-16 units, as a page's `slice` keeps them.
    static func cut(_ text: String, _ count: Int) -> String {
        let units = Array(text.utf16)
        guard units.count > count else { return text }
        return String(decoding: units[..<count], as: UTF16.self)
    }

    /// The gauges the core said to draw, in its order: those that aren't
    /// one are left out, and each is drawn once.
    public static func lines(_ data: [Contract.GaugeLine]) -> [Contract.GaugeLine] {
        var lines: [Contract.GaugeLine] = []
        for one in data {
            let id = one.id.rawValue
            guard ids.contains(id), !lines.contains(where: { $0.id.rawValue == id }) else { continue }
            let level = one.level.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
            lines.append(Contract.GaugeLine(id: one.id, title: cut(one.title, maxTitle), label: cut(one.label, maxLabel), level: level))
            if lines.count == ids.count { break }
        }
        return lines
    }

    /// A gauge's menu as the core said it, if it is the one for `id`: short
    /// lines, not many. Only the network's offers a test.
    public static func menu(_ data: Contract.GaugeMenu, id: String) -> Contract.GaugeMenu? {
        guard data.id.rawValue == id else { return nil }
        var menu = Contract.GaugeMenu(
            id: data.id, title: cut(data.title, maxLine),
            lines: data.lines.prefix(maxLines).map { cut($0, maxLine) },
            apps: data.apps.prefix(topApps).map { Contract.GaugeApp(name: cut($0.name, maxLine), value: cut($0.value, maxLine)) })
        if id == "network", let test = data.test {
            menu.test = Contract.GaugeMenuTest(running: test.running, last: test.last.map { cut($0, maxLine) })
        }
        return menu
    }

    /// What a gauge says in the menu bar: each but the network's starts
    /// with its name, so two percentages side by side can be told apart.
    public static func title(_ line: Contract.GaugeLine) -> String {
        let id = line.id.rawValue
        return id == "network" ? line.title : "\(names[id] ?? id) \(line.title)"
    }

    /// Whether two lists name the same gauges in the same order.
    public static func same(_ a: [Contract.GaugeLine], _ b: [Contract.GaugeLine]) -> Bool {
        a.map(\.id) == b.map(\.id)
    }

    /// What a gauge's menu lists: its name, its details, the apps that used
    /// the most, for the network Test Connection, the Activity Board (which
    /// shows the same and more over time) and Launcher Settings….
    /// `menu` is nil when the core couldn't be asked, and the menu says so.
    public static func entries(id: String, menu: Contract.GaugeMenu?) -> [MenuBarMenu.Entry] {
        var entries: [MenuBarMenu.Entry] = [.heading(MenuBarMenu.menuName(menu?.title ?? names[id] ?? id))]
        if let menu {
            entries += menu.lines.map { .line(MenuBarMenu.menuName($0)) }
        } else {
            entries.append(.line("It couldn’t be read just now."))
        }
        if let menu, !menu.apps.isEmpty {
            entries += [.separator, .heading("Using the Most")]
            entries += menu.apps.map { .line("\(MenuBarMenu.menuName($0.name)): \($0.value)") }
        }
        if let test = menu?.test {
            entries.append(.separator)
            entries.append(test.running ? .line("Testing Connection…") : .command("Test Connection", .testConnection))
            if let last = test.last, !last.isEmpty { entries.append(.line("Last Test: \(MenuBarMenu.menuName(last))")) }
        }
        entries += [.separator, .command("Open Activity Board", .activityBoard), .command("Launcher Settings…", .settings)]
        return entries
    }
}
