import Foundation

/// What needs Accessibility, asked of Offlane's core, which holds the grant
/// and does it: posting keys in the app in front (`launcher.postKeys`),
/// reading what is selected there (`launcher.selectedText`) and whether
/// Offlane is allowed, asking macOS if wanted (`launcher.accessibility`).
/// The launcher needs no permission of its own. Any failure (no core, a
/// core that doesn't know the method, an answer that doesn't come in time)
/// is a no: nothing posted, nothing read, not allowed.
public struct CoreAccess: Sendable {
    /// How long a key or the selection is waited for before it counts as
    /// not done: a paste waits on it, so a core that hangs mustn't.
    public static let answerMs = 1500

    private let core: @Sendable () -> (any CoreCaller)?
    private let answerMs: Int

    public init(core: @escaping @Sendable () -> (any CoreCaller)?, answerMs: Int = CoreAccess.answerMs) {
        self.core = core
        self.answerMs = answerMs
    }

    public init(_ core: any CoreCaller, answerMs: Int = CoreAccess.answerMs) {
        self.init(core: { core }, answerMs: answerMs)
    }

    /// The most keys one `launcher.postKeys` takes in its list form.
    public static let maxKeys = 1024

    /// Presses a key in the app in front (the one-key form); whether it
    /// was posted.
    public func post(_ key: PostedKeys) async -> Bool {
        guard let core = core() else { return false }
        let answer = await within(answerMs) {
            try await core.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: .string(key.wire)))
        }
        return answer.map { Self.posted($0.posted, of: 1) == 1 } ?? false
    }

    /// Presses keys in the app in front, in order, in one call (the list
    /// form, up to `maxKeys`; one key goes in the one-key form); how many
    /// of the first were posted, 0 if it failed.
    public func post(_ keys: [PostedKeys]) async -> Int {
        guard !keys.isEmpty, keys.count <= Self.maxKeys else { return 0 }
        if keys.count == 1 { return await post(keys[0]) ? 1 : 0 }
        guard let core = core() else { return 0 }
        let list = JSONValue.array(keys.map { .string($0.wire) })
        let answer = await within(answerMs) {
            try await core.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: list))
        }
        return answer.map { Self.posted($0.posted, of: keys.count) } ?? 0
    }

    /// How many keys an answer says were posted: a count for a list, a yes
    /// or no for one key (a yes, all of them); never more than were sent.
    static func posted(_ answer: JSONValue, of count: Int) -> Int {
        if let yes = answer.boolValue { return yes ? count : 0 }
        guard let number = answer.safeInteger else { return 0 }
        return min(max(number, 0), count)
    }

    /// What is selected in the focused field of the app with this process;
    /// "" for nothing, nil if it doesn't say.
    public func selectedText(_ pid: Int) async -> String? {
        guard let core = core() else { return nil }
        let answer = await within(answerMs) {
            try await core.call(Contract.Methods.SelectedText.self, Contract.SelectedTextParams(pid: Double(pid)))
        }
        return answer?.text
    }

    /// Whether Offlane has Accessibility. With `ask`, the core has macOS
    /// ask for it, or opens its pane in System Settings, and waits for the
    /// person, so that isn't timed.
    public func trusted(ask: Bool = false) async -> Bool {
        guard let core = core() else { return false }
        let params = Contract.AccessibilityParams(ask: ask ? true : nil)
        let call: @Sendable () async throws -> Contract.AccessibilityAnswer = {
            try await core.call(Contract.Methods.Accessibility.self, params)
        }
        let answer = ask ? try? await call() : await within(answerMs, call)
        return answer?.trusted ?? false
    }

    /// The answer, or nil if it failed or didn't come within `ms`.
    private func within<T: Sendable>(_ ms: Int, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await work() }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(ms))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

extension PostedKeys {
    /// As the core's `launcher.postKeys` names it.
    public var wire: String {
        switch self {
        case .commandV: "cmd+v"
        case .commandC: "cmd+c"
        case .left: "left"
        case .delete: "delete"
        case .space: "space"
        case .tab: "tab"
        case .return: "return"
        }
    }

    /// The key a name is, as `launcher.postKeys` takes them; nil for
    /// another.
    public init?(wire: String) {
        guard let key = Self.all.first(where: { $0.wire == wire }) else { return nil }
        self = key
    }

    public static let all: [PostedKeys] = [.left, .delete, .space, .tab, .commandV, .commandC, .return]
}
