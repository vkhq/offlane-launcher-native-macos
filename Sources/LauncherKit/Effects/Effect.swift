import Foundation

/// Something the core asks the launcher to do on screen, in the panel's
/// stead or with this app's own macOS permissions: open, show in Finder,
/// copy, paste into the app that was in front, read what is selected there,
/// preview, have the person choose an app or a folder, drag files out.
///
/// The core decides every one of them (what an action does, which file,
/// which text, what comes after); the launcher carries them out as given and
/// decides nothing. They come in a run's answer (`RunDone.effects`), in
/// order, and the panel hides after them when the answer says `hide`.
///
/// Today's contract has none of these (the Electron launcher's main process
/// does them itself): this is what the native launcher accepts until the
/// core's own contract names them, and the fake core sends them.
public enum Effect: Codable, Sendable, Equatable {
    /// The panel hides now (for effects that must come after it, as `open`).
    case hide
    /// A note in the footer, for an effect's outcome (`paste`'s
    /// `otherwise`); a run's own note is its answer's `toast`.
    case toast(Toast)
    case open(Open)
    case reveal(Reveal)
    case copy(Copy)
    case paste(Paste)
    case quickLook(QuickLook)
    /// The person chooses an app; the core is then asked `then`, with it.
    case chooseApp(Choose)
    /// The person chooses a folder; the core is then asked `then`, with it.
    case chooseFolder(Choose)
    /// The panel hides and what is selected in the app in front is read;
    /// the core is then asked `then`, with it (`context.selection`).
    case readSelection(Choose)
    /// The pointer is dragging the row: these files go with it.
    case dragOut(DragOut)
    /// A type this launcher doesn't know, kept as it came and left alone.
    case unknown(JSONValue)

    /// An app named by its bundle id, its path, or both.
    public struct AppRef: Codable, Sendable, Equatable {
        public var bundleId: String?
        public var path: String?

        public init(bundleId: String? = nil, path: String? = nil) {
            self.bundleId = bundleId
            self.path = path
        }
    }

    public struct Toast: Codable, Sendable, Equatable {
        public var text: String

        public init(text: String) { self.text = text }
    }

    /// Opens one thing: a URL, a file or folder by its path, or an app;
    /// `with` an app other than its own. The app opened comes to the front.
    public struct Open: Codable, Sendable, Equatable {
        public var url: String?
        public var path: String?
        public var app: AppRef?
        public var with: AppRef?

        public init(url: String? = nil, path: String? = nil, app: AppRef? = nil, with: AppRef? = nil) {
            self.url = url
            self.path = path
            self.app = app
            self.with = with
        }
    }

    /// Shows files in Finder, selected, with Finder in front.
    public struct Reveal: Codable, Sendable, Equatable {
        public var paths: [String]

        public init(paths: [String]) { self.paths = paths }
    }

    /// Puts text, files (by path) or a PNG picture (base64) on the
    /// clipboard, in place of what is there. `transient`: marked as only
    /// passing through, so clipboard history doesn't keep it.
    public struct Copy: Codable, Sendable, Equatable {
        public var text: String?
        public var files: [String]?
        public var png: String?
        public var transient: Bool?

        public init(text: String? = nil, files: [String]? = nil, png: String? = nil, transient: Bool? = nil) {
            self.text = text
            self.files = files
            self.png = png
            self.transient = transient
        }
    }

    /// Pastes text or a PNG picture (base64) into the app that was in front,
    /// the panel hidden first and the clipboard put back after; then ←
    /// `cursorBack` times. If it can't (no Accessibility, a password field
    /// has the keys, the app went), the clipboard is left as it was and
    /// `otherwise` is carried out instead.
    public struct Paste: Codable, Sendable, Equatable {
        public var text: String?
        public var png: String?
        public var cursorBack: Int?
        public var otherwise: [Effect]?

        public init(text: String? = nil, png: String? = nil, cursorBack: Int? = nil, otherwise: [Effect]? = nil) {
            self.text = text
            self.png = png
            self.cursorBack = cursorBack
            self.otherwise = otherwise
        }
    }

    /// Previews a file over the panel; the panel stays and keeps the keys.
    /// Asked again while a preview is up, it closes it.
    public struct QuickLook: Codable, Sendable, Equatable {
        public var path: String

        public init(path: String) { self.path = path }
    }

    /// What the core is asked once a choice is made: a run of `itemId`,
    /// with `action`, and the `token` it gave, echoed.
    public struct Then: Codable, Sendable, Equatable {
        public var itemId: String
        public var action: String?
        public var token: String?

        public init(itemId: String, action: String? = nil, token: String? = nil) {
            self.itemId = itemId
            self.action = action
            self.token = token
        }
    }

    /// A choice for the person to make, in a window of its own: `prompt` is
    /// its button's word, `from` the folder it starts in. Nothing chosen,
    /// nothing more is done.
    public struct Choose: Codable, Sendable, Equatable {
        public var then: Then
        public var prompt: String?
        public var from: String?

        public init(then: Then, prompt: String? = nil, from: String? = nil) {
            self.then = then
            self.prompt = prompt
            self.from = from
        }
    }

    /// Files dragged out of the panel, while the pointer is still down.
    public struct DragOut: Codable, Sendable, Equatable {
        public var paths: [String]

        public init(paths: [String]) { self.paths = paths }
    }

    /// Its type, as the core names it.
    public var type: String {
        switch self {
        case .hide: "hide"
        case .toast: "toast"
        case .open: "open"
        case .reveal: "reveal"
        case .copy: "copy"
        case .paste: "paste"
        case .quickLook: "quickLook"
        case .chooseApp: "chooseApp"
        case .chooseFolder: "chooseFolder"
        case .readSelection: "readSelection"
        case .dragOut: "dragOut"
        case .unknown(let value): value.objectValue?["type"]?.stringValue ?? ""
        }
    }

    public init(from decoder: Decoder) throws {
        let value = try JSONValue(from: decoder)
        self = Effect(value)
    }

    /// Read from the core's JSON: one that isn't an effect this launcher
    /// knows, or isn't shaped as one, is kept as it came, noted once.
    public init(_ value: JSONValue) {
        let type = value.objectValue?["type"]?.stringValue
        do {
            switch type {
            case "hide": self = .hide
            case "toast": self = .toast(try value.decode())
            case "open": self = .open(try value.decode())
            case "reveal": self = .reveal(try value.decode())
            case "copy": self = .copy(try value.decode())
            case "paste": self = .paste(try value.decode())
            case "quickLook": self = .quickLook(try value.decode())
            case "chooseApp": self = .chooseApp(try value.decode())
            case "chooseFolder": self = .chooseFolder(try value.decode())
            case "readSelection": self = .readSelection(try value.decode())
            case "dragOut": self = .dragOut(try value.decode())
            default:
                ContractLog.unknown("Effect", "type", type ?? "(none)")
                self = .unknown(value)
            }
        } catch {
            ContractLog.unknown("Effect", "shape of", type ?? "(none)")
            self = .unknown(value)
        }
    }

    public func encode(to encoder: Encoder) throws {
        try json.encode(to: encoder)
    }

    /// As the core writes it.
    public var json: JSONValue {
        func with(_ body: some Encodable) -> JSONValue {
            var object = JSONObject([("type", .string(type))])
            for (key, value) in (try? JSONValue(encoding: body))?.objectValue ?? JSONObject() { object[key] = value }
            return .object(object)
        }
        switch self {
        case .hide: return ["type": "hide"]
        case .toast(let body): return with(body)
        case .open(let body): return with(body)
        case .reveal(let body): return with(body)
        case .copy(let body): return with(body)
        case .paste(let body): return with(body)
        case .quickLook(let body): return with(body)
        case .chooseApp(let body), .chooseFolder(let body), .readSelection(let body): return with(body)
        case .dragOut(let body): return with(body)
        case .unknown(let value): return value
        }
    }
}

extension Contract.RunDone {
    /// What the launcher is to carry out, in order, before hiding if `hide`
    /// says so. Not in today's contract: read from the field of that name
    /// the generated type keeps as it came.
    public var effects: [Effect] {
        get { unknownFields["effects"]?.arrayValue?.map(Effect.init) ?? [] }
        set { unknownFields["effects"] = newValue.isEmpty ? nil : .array(newValue.map(\.json)) }
    }

    /// A finished run with these effects.
    public static func with(_ effects: [Effect], hide: Bool, toast: String? = nil) -> Contract.RunDone {
        var done = Contract.RunDone(hide: hide, toast: toast)
        done.effects = effects
        return done
    }
}

extension Contract.RunResult {
    /// The effects of a finished run; none for anything else.
    public var effects: [Effect] {
        if case .done(let done) = self { return done.effects }
        return []
    }
}

extension Contract.RunResult {
    /// Whether the panel hides once it is done.
    public var hides: Bool {
        if case .done(let done) = self { return done.hide }
        return false
    }
}
