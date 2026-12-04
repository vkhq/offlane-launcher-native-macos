#if canImport(AppKit)
import Carbon.HIToolbox
import LauncherKit

/// System-wide hotkeys through Carbon's `RegisterEventHotKey`, which works
/// over every app without Accessibility, and reports a combination another
/// app already holds: hotkeys are registered exclusively, so a taken one
/// fails with `eventHotKeyExistsErr` rather than going silently to
/// whichever app asked first.
@MainActor
final class Hotkeys {
    static let shared = Hotkeys()

    /// How a registration went.
    enum Outcome: Equatable {
        /// Registered: presses come to its handler.
        case registered(Handle)
        /// Another app (or this one) already holds it.
        case taken
        /// macOS refused it for another reason.
        case refused(OSStatus)
    }

    /// A registered hotkey, to unregister it with.
    struct Handle: Hashable {
        let id: UInt32
    }

    /// Carbon's signature for this app's hotkeys: "OfLn".
    static let signature: OSType = 0x4F66_4C6E

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    /// Registers `combo`; `onPress` runs on the main thread at each press.
    func register(_ combo: HotkeyCombo, onPress: @escaping () -> Void) -> Outcome {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &ref
        )
        switch (status, ref) {
        case (noErr, let ref?):
            refs[id] = ref
            handlers[id] = onPress
            return .registered(Handle(id: id))
        case (OSStatus(eventHotKeyExistsErr), _):
            return .taken
        default:
            return .refused(status)
        }
    }

    /// Lets go of a hotkey. Unknown handles are ignored.
    func unregister(_ handle: Handle) {
        if let ref = refs.removeValue(forKey: handle.id) { UnregisterEventHotKey(ref) }
        handlers.removeValue(forKey: handle.id)
    }

    /// Runs the handler for a pressed hotkey's id.
    fileprivate func pressed(_ id: EventHotKeyID) {
        guard id.signature == Self.signature else { return }
        handlers[id.id]?()
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), hotkeyPressed, 1, &spec, nil, &eventHandler)
    }
}

/// Carbon calls this on the main thread for every hotkey press.
private func hotkeyPressed(
    _ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &id
    )
    guard status == noErr else { return status }
    MainActor.assumeIsolated { Hotkeys.shared.pressed(id) }
    return noErr
}
#endif

#if canImport(AppKit)
extension HotkeyBook.Registrar {
    /// macOS's, through Carbon (`Hotkeys`).
    @MainActor
    static func carbon(_ hotkeys: Hotkeys = .shared) -> HotkeyBook.Registrar {
        HotkeyBook.Registrar(
            register: { combo, press in
                switch hotkeys.register(combo, onPress: { press() }) {
                case .registered(let handle): (.held, Int(handle.id))
                case .taken: (.taken, nil)
                case .refused(let status): (.refused(status), nil)
                }
            },
            unregister: { token in hotkeys.unregister(Hotkeys.Handle(id: UInt32(token))) })
    }
}
#endif
