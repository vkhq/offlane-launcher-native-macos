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

    /// Presses keys in the app in front; whether they were posted.
    public func post(_ keys: PostedKeys) async -> Bool {
        guard let core = core() else { return false }
        let answer = await within(answerMs) {
            try await core.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: keys.wire))
        }
        return answer?.posted ?? false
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
    /// As the core's `launcher.postKeys` names them.
    public var wire: Contract.PostKeysParamsKeys {
        switch self {
        case .commandV: .cmdV
        case .commandC: .cmdC
        case .left: .left
        case .delete: .delete
        case .space: .space
        case .tab: .tab
        case .return: .return
        }
    }
}
