import AppKit
import Carbon.HIToolbox

/// System-wide keyboard shortcuts. Uses Carbon's RegisterEventHotKey, which
/// works without Accessibility permission (unlike an NSEvent global monitor).
///
/// The shortcuts are fixed and use ⌃⌥⌘ so they rarely clash with other apps:
/// ⌃⌥⌘B opens the popover, ⌃⌥⌘L turns charge control on/off, ⌃⌥⌘T starts or
/// stops a top-up.
@MainActor
final class GlobalHotKeys {
    static let shared = GlobalHotKeys()

    enum Action: UInt32, CaseIterable {
        case togglePopover = 1
        case toggleChargeControl = 2
        case toggleTopUp = 3

        var keyCode: Int {
            switch self {
            case .togglePopover: return kVK_ANSI_B
            case .toggleChargeControl: return kVK_ANSI_L
            case .toggleTopUp: return kVK_ANSI_T
            }
        }

        /// How the shortcut reads in Settings.
        var display: String {
            switch self {
            case .togglePopover: return "⌃⌥⌘B"
            case .toggleChargeControl: return "⌃⌥⌘L"
            case .toggleTopUp: return "⌃⌥⌘T"
            }
        }

        var title: String {
            switch self {
            case .togglePopover: return "Open the menu bar popover"
            case .toggleChargeControl: return "Turn charge control on or off"
            case .toggleTopUp: return "Start or stop a top-up"
            }
        }
    }

    private static let signature: OSType = 0x5754_4C59  // 'WTLY'
    private var refs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var perform: ((Action) -> Void)?

    /// Register every shortcut, or unregister them all when `enabled` is false.
    func setEnabled(_ enabled: Bool, perform: @escaping (Action) -> Void) {
        unregister()
        guard enabled else { return }
        self.perform = perform
        installHandlerIfNeeded()
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        for action in Action.allCases {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            if RegisterEventHotKey(UInt32(action.keyCode), modifiers, id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            }
        }
    }

    private func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == GlobalHotKeys.signature,
                  let action = GlobalHotKeys.Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            // Carbon delivers hot keys on the main thread.
            MainActor.assumeIsolated { GlobalHotKeys.shared.perform?(action) }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }
}
