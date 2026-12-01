import AppKit
import Carbon.HIToolbox

/// System-wide shortcut via Carbon `RegisterEventHotKey` — needs no Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    var onPress: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func apply() {
        unregister()
        let settings = AppSettings.shared
        guard settings.hotKeyEnabled else { return }
        register(settings.hotKey)
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func register(_ combo: KeyCombo) {
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x5354_5348), id: 1) // 'STSH'
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            NSLog("Stash: failed to register hot key (\(status))")
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { HotKeyCenter.shared.onPress?() }
            }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }
}
